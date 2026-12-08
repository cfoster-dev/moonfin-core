import TVServices

private enum TopShelfShared {
    static let appGroupIdentifier = "group.com.annwn.gwyn"
    static let cacheFileName = "topshelf_cache.json"

    static var cacheFileURL: URL? {
        guard let container = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) else { return nil }
        return container
            .appendingPathComponent("Library/Caches", isDirectory: true)
            .appendingPathComponent(cacheFileName)
    }
}

private struct TopShelfCachePayload: Codable {
    struct Section: Codable {
        let id: String
        let title: String
        let items: [Item]
        let landscape: Bool?
    }

    struct Item: Codable {
        let id: String
        let title: String
        let imageURL: String?
        let contentImageURL: String?
        let imageURL2x: String?
        let displayURL: String
        let playURL: String
        let playbackProgress: Double?
    }

    let sections: [Section]
}

final class ServiceProvider: TVTopShelfContentProvider {

    override func loadTopShelfContent(completionHandler: @escaping ((any TVTopShelfContent)?) -> Void) {
        completionHandler(buildContent())
    }

    private func buildContent() -> TVTopShelfContent? {
        guard let fileURL = TopShelfShared.cacheFileURL,
              let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(TopShelfCachePayload.self, from: data)
        else { return nil }

        var collections: [TVTopShelfItemCollection<TVTopShelfSectionedItem>] = []
        for section in payload.sections {
            let items: [TVTopShelfSectionedItem] = section.items.map { cachedItem in
                let item = TVTopShelfSectionedItem(identifier: cachedItem.id)
                item.title = cachedItem.title
                item.imageShape = .poster
                if let progress = cachedItem.playbackProgress, progress > 0 {
                    item.playbackProgress = min(max(progress, 0.0), 1.0)
                }
                configureImages(for: item, cachedItem: cachedItem)
                if let playURL = URL(string: cachedItem.playURL) {
                    item.playAction = TVTopShelfAction(url: playURL)
                }
                if let displayURL = URL(string: cachedItem.displayURL) {
                    item.displayAction = TVTopShelfAction(url: displayURL)
                }
                return item
            }
            if !items.isEmpty {
                let collection = TVTopShelfItemCollection(items: items)
                collection.title = section.title
                collections.append(collection)
            }
        }

        guard !collections.isEmpty else {
            return nil
        }

        return TVTopShelfSectionedContent(sections: collections)
    }

    private func configureImages(
        for item: TVTopShelfSectionedItem,
        cachedItem: TopShelfCachePayload.Item
    ) {
        let image1x = firstValidURL(cachedItem.contentImageURL, cachedItem.imageURL)
        let image2x = firstValidURL(cachedItem.imageURL2x)
        let resolved1x = image1x ?? image2x
        let resolved2x = image2x ?? image1x
        if let resolved1x {
            item.setImageURL(resolved1x, for: .screenScale1x)
        }
        if let resolved2x {
            item.setImageURL(resolved2x, for: .screenScale2x)
        }
    }

    private func firstValidURL(_ candidates: String?...) -> URL? {
        for candidate in candidates {
            guard let candidate, !candidate.isEmpty, let url = URL(string: candidate) else {
                continue
            }
            return url
        }
        return nil
    }
}
