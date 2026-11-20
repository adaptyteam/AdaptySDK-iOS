import SwiftUI

@MainActor
struct RemoteImage<Placeholder: View>: View {
    private let url: URL
    private let placeholder: () -> Placeholder
    private let onSuccess: (@MainActor (MediaCacheHit) -> Void)?
    private let onFailure: (@MainActor (Error) -> Void)?
    private var isResizable: Bool = false
    #if canImport(UIKit)
    private var playback: VC.Image.Playback?
    private var tint: Color?
    #endif

    init(
        url: URL,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
        onSuccess: (@MainActor (MediaCacheHit) -> Void)? = nil,
        onFailure: (@MainActor (Error) -> Void)? = nil
    ) {
        self.url = url
        self.placeholder = placeholder
        self.onSuccess = onSuccess
        self.onFailure = onFailure
    }

    func resizable() -> Self {
        var copy = self
        copy.isResizable = true
        return copy
    }

    #if canImport(UIKit)
    /// Plays the frames of an animated file. Without it the first frame is shown.
    func playback(_ playback: VC.Image.Playback?, tint: Color?) -> Self {
        var copy = self
        copy.playback = playback
        copy.tint = tint
        return copy
    }
    #endif

    var body: some View {
        #if canImport(UIKit)
        if isResizable, let playback {
            animatableBody(playback: playback, tint: tint)
        } else {
            staticBody
        }
        #else
        staticBody
        #endif
    }

    #if canImport(UIKit)
    private func animatableBody(playback: VC.Image.Playback, tint: Color?) -> some View {
        KFAnimatableImage
            .url(url)
            .configure { $0.with(tint: tint, playback: playback) }
            .targetCache(MediaCache.cache)
            .downloader(MediaCache.downloader)
            .onSuccess { result in
                onSuccess?(MediaCacheHit(result.cacheType))
            }
            .onFailure { error in
                onFailure?(error)
            }
            .placeholder { placeholder() }
    }
    #endif

    @ViewBuilder
    private var staticBody: some View {
        let image = KFImage
            .url(url)
            .targetCache(MediaCache.cache)
            .downloader(MediaCache.downloader)
            .onSuccess { result in
                onSuccess?(MediaCacheHit(result.cacheType))
            }
            .onFailure { error in
                onFailure?(error)
            }
            .placeholder { placeholder() }

        if isResizable {
            image.resizable()
        } else {
            image
        }
    }
}
