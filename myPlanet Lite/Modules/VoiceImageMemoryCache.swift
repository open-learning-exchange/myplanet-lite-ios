import UIKit

enum VoiceImageMemoryCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for path: String) -> UIImage? {
        cache.object(forKey: path as NSString)
    }

    static func store(_ image: UIImage, for path: String) {
        cache.setObject(image, forKey: path as NSString)
    }
}
