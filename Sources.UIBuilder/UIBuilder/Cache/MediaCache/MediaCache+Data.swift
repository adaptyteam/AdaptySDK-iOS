import Foundation

/// Bytes of files the SDK does not interpret, kept in the disk storage of the
/// images. The downloader of the images is of no use here: it always runs the
/// bytes through an image processor, which fails for anything but an image.
extension MediaCache {
    @MainActor
    static var dataSession = URLSession(configuration: .ephemeral)

    @MainActor
    private static var dataTasks: [URL: Task<Data, any Error>] = [:]

    /// Separates the bytes from an image cached for the same URL.
    static func dataKey(_ url: URL) -> String { "adapty.data:\(url.absoluteString)" }

    /// Starts loading `url` into the disk storage, or joins the load in progress.
    ///
    /// The disk is read inside the task, so nothing can start a second load
    /// between a miss on the disk and the start of the first one. A failed task
    /// is forgotten: the next request starts over.
    @MainActor
    @discardableResult
    static func storeData(_ url: URL) -> Task<Data, any Error> {
        if let task = dataTasks[url] { return task }

        let storage = cache.diskStorage
        let session = dataSession
        let task = Task {
            defer { dataTasks[url] = nil }
            do {
                return try await loadData(url, storage: storage, session: session)
            } catch {
                Log.cache.warn("data load error: \(error), url: \(url)")
                throw error
            }
        }
        dataTasks[url] = task
        return task
    }

    /// Cancelling the caller does not cancel the load: it is shared.
    @MainActor
    static func fetchData(_ url: URL) async throws -> Data {
        try await storeData(url).value
    }

    @concurrent
    private nonisolated static func loadData(
        _ url: URL,
        storage: DiskStorage.Backend<Data>,
        session: URLSession
    ) async throws -> Data {
        // Already on the disk, and the app may replace it at any moment.
        if url.isFileURL { return try Data(contentsOf: url) }

        let key = dataKey(url)
        if let data = try? storage.value(forKey: key) { return data }

        let (data, response) = try await session.data(from: url)
        if let response = response as? HTTPURLResponse, !(200 ..< 300).contains(response.statusCode) {
            throw URLError(.badServerResponse, userInfo: [
                NSURLErrorFailingURLErrorKey: url,
                NSLocalizedDescriptionKey: "HTTP status \(response.statusCode)",
            ])
        }

        do {
            try storage.store(value: data, forKey: key)
        } catch {
            // The bytes are fine, only the next launch has to load them again.
            Log.cache.warn("data store error: \(error), url: \(url)")
        }
        return data
    }
}
