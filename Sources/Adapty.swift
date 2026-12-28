//
//  Adapty.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 24.09.2022.
//

import Foundation

private let log = Log.default

@AdaptyActor
public final class Adapty {
    let profileStorage: ProfileStorage

    let apiKeyPrefix: String

    let backend: Backend
    let httpSession: Backend.MainExecutor
    let httpFallbackSession: Backend.FallbackExecutor
    let httpConfigsSession: Backend.ConfigsExecutor

    let receiptManager: StoreKitReceiptManager
    let transactionManager: TransactionManager
    let productsManager: ProductsManager
    var purchaser: StoreKitPurchaser?
    var skMessageManager: AnyObject?

    package let observerMode: Bool

    let purchasePayloadStorage: PurchasePayloadStorage

    init(
        configuration: AdaptyConfiguration,
        backend: Backend
    ) async {
        observerMode = configuration.observerMode
        apiKeyPrefix = configuration.apiKeyPrefix
        self.backend = backend
        profileStorage = ProfileStorage()
        httpSession = backend.createDefaultExecutor()
        httpFallbackSession = backend.createFallbackExecutor()
        httpConfigsSession = backend.createConfigsExecutor()

        let productVendorIdsStorage = BackendProductInfoStorage()
        await PurchasePayloadStorage.migration(for: ProfileStorage.userId)
        purchasePayloadStorage = PurchasePayloadStorage()

        if configuration.transactionFinishBehavior != .manual {
            _ = await PurchasePayloadStorage.removeAllUnfinishedTransactionState()
        }

        #if os(iOS) || os(visionOS)
        if #available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *),
           configuration.storeMessagesHandling == .manual
        {
            skMessageManager = await StoreKitMessageManager()
        }
        #endif

        receiptManager = StoreKitReceiptManager(
            httpSession: httpSession
        )

        transactionManager = TransactionManager(
            httpSession: httpSession,
            storage: purchasePayloadStorage
        )

        let productsManager = ProductsManager(
            apiKeyPrefix: apiKeyPrefix,
            session: httpSession,
            storage: productVendorIdsStorage
        )
        self.productsManager = productsManager

        sharedProfileManager = restoreProfileManager(configuration)

        if !observerMode {
            purchaser = StoreKitPurchaser.startObserving(
                transactionSynchronizer: self,
                subscriptionOfferSigner: self,
                productsManager: productsManager,
                storage: purchasePayloadStorage
            )
        }

        startSyncIPv4OnceIfNeeded()
    }

    private var sharedProfileManager: ProfileManager.Shared?

    private func restoreProfileManager(
        _ configuration: AdaptyConfiguration
    ) -> ProfileManager.Shared {
        let currentProfileId = profileStorage.profileId
        let newCustomerUserId = configuration.customerUserId
        let newAppAccountToken = newCustomerUserId != nil ? configuration.appAccountToken : nil
        let currentAppAccountToken = profileStorage.appAccountToken()
        profileStorage.setAppAccountToken(newAppAccountToken)

        let newUserId = AdaptyUserId(
            profileId: currentProfileId,
            customerId: newCustomerUserId
        )

        guard let currentProfile = profileStorage.profile else {
            // no existing user found
            return .creating(
                next: .init(userId: newUserId),
                task: createNewProfileOnServer(newUserId, newAppAccountToken)
            )
        }

        guard let next = OfflineProfileManager.ifNeedCreateNewUser(
            currentProfile.value,
            currentAppAccountToken,
            newCustomerUserId,
            newAppAccountToken
        ) else {
            return .current(.init(
                storage: profileStorage,
                profile: currentProfile,
                sentEnvironment: .none
            ))
        }

        return .creating(
            next: next,
            task: createNewProfileOnServer(next.userId, newAppAccountToken)
        )
    }

    private func createNewProfileOnServer(
        _ newUserId: AdaptyUserId,
        _ appAccountToken: UUID?
    ) -> Task<ProfileManager, Error> {
        Task.detached(priority: .userInitiated) { @AdaptyActor @Sendable () async throws -> ProfileManager in
            while !Task.isCancelled {
                let analyticsDisabled = (try? self.profileStorage.externalAnalyticsDisabled(for: newUserId)) ?? false
                let meta = await Environment.Meta(includedAnalyticIds: !analyticsDisabled)
                let httpSession = self.httpSession

                let result = await Result.from { () throws -> (VH<AdaptyProfile>, CrossPlacementState) in
                    let response = try await httpSession.createProfile(
                        userId: newUserId,
                        appAccountToken: appAccountToken,
                        parameters: AdaptyProfileParameters(analyticsDisabled: analyticsDisabled),
                        environmentMeta: meta
                    )

                    var crossPlacementState = CrossPlacementState.defaultForNewUser
                    if newUserId.isNotEqualProfileId(response) {
                        crossPlacementState = try await httpSession.fetchCrossPlacementState(
                            userId: response.userId
                        )
                    }
                    return (response, crossPlacementState)
                }

                guard case let .creating(next, _) = self.sharedProfileManager,
                      newUserId == next.userId,
                      !Task.isCancelled
                else {
                    throw AdaptyError.profileWasChanged()
                }

                switch result {
                case let .success((createdProfile, crossPlacementState)):
                    if newUserId.isNotEqualProfileId(createdProfile) {
                        self.profileStorage.clearProfile(newProfile: createdProfile)
                    } else {
                        self.profileStorage.setIdentifiedProfile(createdProfile)
                    }

                    await CrossPlacementStorage.set(
                        crossPlacementState: crossPlacementState,
                        for: createdProfile.userId
                    )

                    let manager = ProfileManager(
                        storage: self.profileStorage,
                        profile: createdProfile,
                        sentEnvironment: meta.sentEnvironment
                    )
                    self.sharedProfileManager = .current(manager)
                    return manager

                case .failure:
                    // TODO: ???
                    // if let error = error.wrapped as? HTTPError {
                    //     self.callProfileManagerCompletionHandlers(.failure(.profileCreateFailed(error)))
                    // }
                    // TODO: is wrong api key - return error

                    try? await Task.sleep(duration: .milliseconds(100))
                    continue
                }
            }
            throw AdaptyError.profileWasChanged()
        }
    }
}

extension Adapty {
    func identify(
        toCustomerUserId newCustomerUserId: String,
        withAppAccountToken newAppAccountToken: UUID?
    ) async throws(AdaptyError) {
        let currentAppAccountToken = profileStorage.appAccountToken()
        profileStorage.setAppAccountToken(newAppAccountToken)
        let currentProfileId = profileStorage.profileId
        var next: OfflineProfileManager

        switch sharedProfileManager {
        case nil:
            next = .init(userId: .init(profileId: currentProfileId, customerId: newCustomerUserId))

        case let .current(manager):
            if let value = OfflineProfileManager.ifNeedCreateNewUser(
                manager.currentProfile,
                currentAppAccountToken,
                newCustomerUserId,
                newAppAccountToken
            ) {
                next = value
            } else {
                return
            }

        case let .creating(manager, task):
            if let value = OfflineProfileManager.ifNeedCreateNewUser(
                manager.currentProfile,
                currentAppAccountToken,
                newCustomerUserId,
                newAppAccountToken
            ) {
                next = value
                task.cancel()
            } else {
                _ = try await task.profileManager
                return
            }
        }

        if next.userId.isNotEqualProfileId(currentProfileId) {
            log.info("Fixed incorrect profileId form: \(next.userId.profileId) to: \(currentProfileId) ")
            next = .init(userId: .init(profileId: currentProfileId, customerId: newCustomerUserId))
        }

        log.verbose("start identify \(next.userId) ")

        // Another identified user takes over; an anonymous user who identifies keeps the profile.
        if let currentCustomerId = self.userId?.customerId, currentCustomerId != newCustomerUserId {
            ProfileUpdates.shared.reset()
        }

        let task = createNewProfileOnServer(next.userId, newAppAccountToken)
        sharedProfileManager = .creating(
            next: next,
            task: task
        )

        _ = try await task.profileManager
    }

    func logout() async throws(AdaptyError) {
        switch sharedProfileManager {
        case nil:
            break
        case let .current(manager):
            if manager.userId.isAnonymous {
                throw .unidentifiedUserLogout()
            }
        case let .creating(creating, task):
            if creating.userId.isAnonymous {
                _ = try await task.profileManager
                return
            }
            task.cancel()
        }

        profileStorage.clearProfile()
        ProfileUpdates.shared.reset()

        let newAnonymousUserId = AdaptyUserId(
            profileId: profileStorage.profileId,
            customerId: nil
        )

        log.verbose("logout \(newAnonymousUserId) ")

        let task = createNewProfileOnServer(newAnonymousUserId, nil)
        sharedProfileManager = .creating(
            next: .init(userId: newAnonymousUserId),
            task: task
        )
        _ = try await task.profileManager
    }
}

private extension ProfileManager {
    enum Shared {
        case current(ProfileManager)
        case creating(next: OfflineProfileManager, task: Task<ProfileManager, Error>)
    }
}

private extension Task where Success == ProfileManager {
    var profileManager: ProfileManager {
        get async throws(AdaptyError) {
            do {
                return try await value
            } catch {
                if let adaptyError = error as? AdaptyError {
                    throw adaptyError
                }
                throw .profileWasChanged()
            }
        }
    }
}

extension Adapty {
    var userId: AdaptyUserId? {
        switch sharedProfileManager {
        case nil:
            nil
        case let .current(manager):
            manager.userId
        case let .creating(next, _):
            next.userId
        }
    }

    var profileManager: ProfileManager? {
        if case let .current(manager) = sharedProfileManager {
            manager
        } else {
            nil
        }
    }

    var offlineProfileManager: OfflineProfileManager? {
        if case let .creating(manager, _) = sharedProfileManager {
            manager
        } else {
            nil
        }
    }

    func profileManager(withProfileId userId: AdaptyUserId) throws(AdaptyError) -> ProfileManager? {
        guard let manager = profileManager else { return nil }
        guard manager.isEqualProfileId(userId) else { throw .profileWasChanged() }
        return manager
    }

    var createdProfileManager: ProfileManager {
        get async throws(AdaptyError) {
            switch sharedProfileManager {
            case nil:
                throw .notActivated()
            case let .current(manager):
                return manager
            case let .creating(_, task):
                do {
                    return try await withTaskCancellationWithError(CancellationError()) {
                        try await task.profileManager
                    }
                } catch {
                    if let adaptyError = error as? AdaptyError {
                        throw adaptyError
                    }
                    throw .profileWasChanged()
                }
            }
        }
    }
}

extension ProfileManager? {
    func orThrows(file: String = #fileID, function: String = #function, line: UInt = #line) throws(AdaptyError) -> ProfileManager {
        switch self {
        case nil:
            throw .profileWasChanged(file: file, function: function, line: line)
        case let value?:
            value
        }
    }
}
