import CoreGraphics
import UIKit

/// The game's 1280x720 screen: a bitmap the game draws into with (0, 0) at
/// the top left, like SDL. Each frame it becomes an image that the view
/// scales to fit the phone.
final class Canvas {
	static let width = 1280
	static let height = 720

	let ctx: CGContext

	init() {
		let space = CGColorSpace(name: CGColorSpace.sRGB)!
		ctx = CGContext(data: nil, width: Canvas.width, height: Canvas.height, bitsPerComponent: 8,
		                bytesPerRow: 0, space: space,
		                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
		// Top-left origin, y going down
		ctx.translateBy(x: 0, y: CGFloat(Canvas.height))
		ctx.scaleBy(x: 1, y: -1)
		ctx.interpolationQuality = .medium
	}

	func fill(_ rect: CGRect, _ color: CGColor) {
		ctx.setFillColor(color)
		ctx.fill(rect)
	}

	func stroke(_ rect: CGRect, _ color: CGColor, width: CGFloat) {
		ctx.setStrokeColor(color)
		ctx.setLineWidth(width)
		ctx.stroke(rect.insetBy(dx: width / 2, dy: width / 2))
	}

	func draw(_ image: CGImage, x: Int, y: Int, flipped: Bool = false) {
		draw(image, in: CGRect(x: x, y: y, width: image.width, height: image.height), flipped: flipped)
	}

	/// Draws an image upright in rect (or mirrored left to right).
	func draw(_ image: CGImage, in r: CGRect, flipped: Bool = false) {
		if r.maxX < 0 || r.minX > CGFloat(Canvas.width) || r.maxY < 0 || r.minY > CGFloat(Canvas.height) {
			return
		}
		ctx.saveGState()
		if flipped {
			ctx.translateBy(x: r.maxX, y: r.maxY)
			ctx.scaleBy(x: -1, y: -1)
		} else {
			ctx.translateBy(x: r.minX, y: r.maxY)
			ctx.scaleBy(x: 1, y: -1)
		}
		ctx.draw(image, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
		ctx.restoreGState()
	}

	/// Additive blending with fading, for explosions (SDL_BLENDMODE_ADD).
	func drawAdditive(_ image: CGImage, x: Int, y: Int, alpha: CGFloat) {
		ctx.saveGState()
		ctx.setBlendMode(.plusLighter)
		ctx.setAlpha(alpha)
		draw(image, x: x, y: y)
		ctx.restoreGState()
	}

	func makeImage() -> CGImage? {
		ctx.makeImage()
	}
}

/// Loading and preparing the game's pictures.
enum Images {
	private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
	private static let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

	/// Loads Game/images/<name>.png, decoded up front so drawing is fast.
	static func load(_ name: String) -> CGImage {
		if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Game/images"),
		   let ui = UIImage(contentsOfFile: url.path), let cg = ui.cgImage,
		   let decoded = redraw(cg, width: cg.width, height: cg.height) {
			return decoded
		}
		NSLog("SpaceAnarchy: couldn't load %@", name)
		return blank(1, 1)
	}

	static func blank(_ w: Int, _ h: Int) -> CGImage {
		let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
		return c.makeImage()!
	}

	/// Part of an image, optionally resized.
	static func crop(_ image: CGImage, _ rect: CGRect, scaledTo size: CGSize? = nil) -> CGImage {
		guard let part = image.cropping(to: rect) else { return blank(1, 1) }
		guard let size = size else { return part }
		return redraw(part, width: Int(size.width), height: Int(size.height)) ?? part
	}

	static func redraw(_ image: CGImage, width: Int, height: Int) -> CGImage? {
		guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
		                        space: space, bitmapInfo: info) else { return nil }
		c.interpolationQuality = .high
		c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
		return c.makeImage()
	}

	/// The image with its colours multiplied by (r, g, b), like SDL_SetTextureColorMod.
	static func tinted(_ image: CGImage, r: Int, g: Int, b: Int) -> CGImage {
		let w = image.width, h = image.height
		guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
		                        space: space, bitmapInfo: info), let data = c.data else { return image }
		c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
		let p = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
		for i in stride(from: 0, to: w * h * 4, by: 4) {
			// Bytes are B, G, R, A (premultiplied)
			p[i] = UInt8(Int(p[i]) * b / 255)
			p[i + 1] = UInt8(Int(p[i + 1]) * g / 255)
			p[i + 2] = UInt8(Int(p[i + 2]) * r / 255)
		}
		return c.makeImage() ?? image
	}
}

/// The bitmap font in font.png: characters ' ' to 'Z', 18x28 each, in any colour.
final class BitmapFont {
	static let glyphWidth = 18
	static let glyphHeight = 28

	private let atlas: CGImage
	private var glyphsByColour: [Int: [CGImage]] = [:]

	init(atlas: CGImage) {
		self.atlas = atlas
	}

	/// The glyph images for a colour; index 0 is ' '.
	func glyphs(r: Int, g: Int, b: Int) -> [CGImage] {
		let key = (r << 16) | (g << 8) | b
		if let cached = glyphsByColour[key] { return cached }
		let source = (r, g, b) == (255, 255, 255) ? atlas : Images.tinted(atlas, r: r, g: g, b: b)
		let count = atlas.width / BitmapFont.glyphWidth
		var list: [CGImage] = []
		for i in 0..<count {
			list.append(Images.crop(source, CGRect(x: i * BitmapFont.glyphWidth, y: 0,
			                                       width: BitmapFont.glyphWidth, height: BitmapFont.glyphHeight)))
		}
		glyphsByColour[key] = list
		return list
	}
}
