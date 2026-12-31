#if !os(watchOS)
import CoreImage.CIFilterBuiltins
#endif
import ImageIO
import SwiftUI

final class Picture {
	let pixels: CGImage, orientation: Image.Orientation
	init?(_ file: Data) {
		guard let source = CGImageSourceCreateWithData(file as CFData, nil), let pixels = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
		let kept = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
		self.pixels = pixels
		orientation = switch (kept?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) {
		case .upMirrored: .upMirrored
		case .down: .down
		case .downMirrored: .downMirrored
		case .left: .left
		case .leftMirrored: .leftMirrored
		case .right: .right
		case .rightMirrored: .rightMirrored
		default: .up
		}
	}
	#if os(watchOS)
	func blurred(_ radius: CGFloat) -> CGImage { pixels }
	#else
	private var blur: (radius: CGFloat, pixels: CGImage)?
	// Blurred in its own pixels, as the older hosts do, and once.
	func blurred(_ radius: CGFloat) -> CGImage {
		if radius <= 0 { return pixels }
		if let blur, blur.radius == radius { return blur.pixels }
		let clear = CIImage(cgImage: pixels), filter = CIFilter.gaussianBlur()
		(filter.inputImage, filter.radius) = (clear.clampedToExtent(), Float(radius))
		let made = filter.outputImage.flatMap { CIContext().createCGImage($0, from: clear.extent) } ?? pixels
		blur = (radius, made)
		return made
	}
	#endif
	var size: CGSize {
		switch orientation {
		case .left, .leftMirrored, .right, .rightMirrored: CGSize(width: pixels.height, height: pixels.width)
		default: CGSize(width: pixels.width, height: pixels.height)
		}
	}
}

let pictures = NSCache<NSString, Picture>()
var loading: Int32 = 0
@_cdecl("niImagesLoading") func niImagesLoading() -> Int32 { loading }

// Tells the program of each picture or failure in a later turn, as the UIKit host does.
func load(_ m: Model, _ source: String) {
	if source == m.source { return }
	m.source = source
	m.image = nil
	m.redraw()
	if source.isEmpty { return }
	func show(_ picture: Picture?, _ failure: String) {
		guard m.source == source else { return }
		m.image = picture
		m.redraw()
		neonControl(m.tag, picture == nil ? 6 : 5, failure, Float(picture?.size.width ?? 0), Float(picture?.size.height ?? 0))
	}
	if let kept = pictures.object(forKey: source as NSString) {
		m.image = kept
		return DispatchQueue.main.async { show(kept, "") }
	}
	fetch(source, show)
}

func fetch(_ source: String, _ done: @escaping (Picture?, String) -> Void) {
	guard let url = URL(string: source) else { return DispatchQueue.main.async { done(nil, "malformed URI") } }
	loading += 1
	URLSession.shared.dataTask(with: url) { file, response, error in
		let picture = file.flatMap(Picture.init), status = (response as? HTTPURLResponse)?.statusCode ?? 200
		let failure = error?.localizedDescription ?? (200..<300 ~= status ? picture == nil ? "cannot decode image" : "" : "HTTP \(status)")
		DispatchQueue.main.async {
			loading -= 1
			if failure.isEmpty, let picture { pictures.setObject(picture, forKey: source as NSString) }
			done(failure.isEmpty ? picture : nil, failure)
		}
	}.resume()
}

#if os(iOS)
// src/platform/ios/app.m and the modules behind it answer for the app, as on the UIKit host. They ask this file for a picture.
@_cdecl("niImageFetch") func niImageFetch(_ source: NSString, _ done: @escaping @convention(block) (UIImage?, NSString?) -> Void) {
	func tell(_ picture: Picture?, _ failure: String) {
		done(picture.map { UIImage(cgImage: $0.pixels, scale: 1, orientation: $0.size.width == CGFloat($0.pixels.width) ? .up : .right) }, failure.isEmpty ? nil : failure as NSString)
	}
	if let kept = pictures.object(forKey: source) { DispatchQueue.main.async { tell(kept, "") } } else { fetch(source as String, tell) }
}
#endif
