import SwiftUI

#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

extension Image {
    /// UIImage / NSImage をまとめて扱うためのヘルパー。
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self = Image(nsImage: platformImage)
        #else
        self = Image(uiImage: platformImage)
        #endif
    }
}

enum ImageDataHelper {
    /// Data から SwiftUI.Image を生成。変換失敗時は nil。
    static func image(from data: Data) -> Image? {
        #if os(macOS)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #endif
    }

    /// PlatformImage を PNG Data に変換。
    static func pngData(from image: PlatformImage) -> Data? {
        #if os(macOS)
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
        #else
        return image.pngData()
        #endif
    }
}
