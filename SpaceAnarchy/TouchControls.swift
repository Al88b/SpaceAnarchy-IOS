import UIKit

/// The on-screen control pad: an eight-way D-pad in the bottom-left corner
/// and a FIRE button in the bottom-right, drawn see-through over the game.
/// Several fingers work at once, so you can move and fire together, and
/// sliding a thumb around the D-pad changes direction without lifting it.
///
/// The controls hide themselves when a keyboard or controller is used and
/// come back as soon as the screen is touched.
final class TouchControls {
	enum Mode {
		/// No controls: the high score name screen, which has its own keyboard.
		case none
		/// Title and high score screens: FIRE starts a game, and so does a tap anywhere.
		case menu
		/// Playing: D-pad and FIRE.
		case play
	}

	var up = false, down = false, left = false, right = false, fire = false

	/// False after keyboard or controller input; true again on the next touch.
	var visible = true

	// Layout, in points
	private(set) var padCentre = CGPoint.zero
	private(set) var padSize: CGFloat = 0
	private(set) var fireCentre = CGPoint.zero
	private(set) var fireRadius: CGFloat = 0
	private(set) var laidOut = false

	/// Places the controls for a screen of the given size, keeping clear of
	/// the safe-area insets (the notch or Dynamic Island, and the home bar).
	func layout(size: CGSize, safe: UIEdgeInsets) {
		let margin: CGFloat = 20
		padSize = min(190, size.height * 0.48)
		fireRadius = min(56, size.height * 0.15)
		padCentre = CGPoint(x: safe.left + margin + padSize / 2,
		                    y: size.height - safe.bottom - margin - padSize / 2)
		fireCentre = CGPoint(x: size.width - safe.right - margin - fireRadius * 1.15, y: padCentre.y)
		laidOut = true
	}

	func releaseAll() {
		up = false; down = false; left = false; right = false; fire = false
	}

	/// Works out what is pressed from every finger touching the screen.
	func update(points: [CGPoint], mode: Mode) {
		visible = true
		var u = false, d = false, l = false, r = false, f = false

		if laidOut {
			for p in points {
				if mode == .menu {
					// Any finger anywhere is FIRE on the menus
					f = true
					continue
				}
				guard mode == .play else { continue }

				let fx = p.x - fireCentre.x, fy = p.y - fireCentre.y
				if fx * fx + fy * fy <= (fireRadius * 1.4) * (fireRadius * 1.4) {
					f = true
					continue
				}

				// D-pad: generous touch area, a small dead spot in the middle,
				// and eight directions, each 45 degrees wide with diagonals
				// between the arrows
				let px = p.x - padCentre.x, py = p.y - padCentre.y
				let dist = hypot(px, py)
				if dist <= padSize * 0.85 && dist >= padSize * 0.12 {
					let ang = atan2(py, px) * 180 / .pi // 0 = right, 90 = down
					if ang > -67.5 && ang < 67.5 { r = true }
					if ang > 22.5 && ang < 157.5 { d = true }
					if ang > 112.5 || ang < -112.5 { l = true }
					if ang > -157.5 && ang < -22.5 { u = true }
				}
			}
		}

		up = u; down = d; left = l; right = r; fire = f
	}

	/// A summary of everything drawn, so the view only redraws when it changes.
	func appearance(mode: Mode) -> Int {
		guard visible && laidOut && mode != .none else { return 0 }
		var a = mode == .play ? 2 : 1
		for (i, on) in [up, down, left, right, fire].enumerated() where on { a |= 4 << i }
		return a
	}
}

/// Draws the touch controls over the game.
final class TouchControlsView: UIView {
	var controls: TouchControls?
	var mode: TouchControls.Mode = .menu
	private var lastAppearance = -1

	override init(frame: CGRect) {
		super.init(frame: frame)
		isOpaque = false
		backgroundColor = .clear
		isUserInteractionEnabled = false
		contentMode = .redraw
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	/// Redraws if anything about the controls changed.
	func refresh(mode: TouchControls.Mode) {
		self.mode = mode
		let a = controls?.appearance(mode: mode) ?? 0
		if a != lastAppearance {
			lastAppearance = a
			setNeedsDisplay()
		}
	}

	func forceRedraw() {
		lastAppearance = -1
	}

	override func draw(_ rect: CGRect) {
		guard let c = controls, c.visible, c.laidOut, mode != .none else { return }
		if mode == .play {
			drawPad(c)
		}
		drawFire(c)
	}

	private func drawPad(_ c: TouchControls) {
		let a = c.padSize / 3 // width of each arm of the cross
		let h = c.padSize / 2
		let cx = c.padCentre.x, cy = c.padCentre.y
		let radius = a * 0.2

		let vertical = UIBezierPath(roundedRect: CGRect(x: cx - a / 2, y: cy - h, width: a, height: 2 * h), cornerRadius: radius)
		let horizontal = UIBezierPath(roundedRect: CGRect(x: cx - h, y: cy - a / 2, width: 2 * h, height: a), cornerRadius: radius)

		UIColor(white: 1, alpha: 70 / 255).setFill()
		vertical.fill()
		horizontal.fill()

		// Lit-up arms for the directions being pressed
		UIColor(red: 128 / 255, green: 1, blue: 128 / 255, alpha: 130 / 255).setFill()
		if c.up { UIBezierPath(roundedRect: CGRect(x: cx - a / 2, y: cy - h, width: a, height: h - a / 2), cornerRadius: radius).fill() }
		if c.down { UIBezierPath(roundedRect: CGRect(x: cx - a / 2, y: cy + a / 2, width: a, height: h - a / 2), cornerRadius: radius).fill() }
		if c.left { UIBezierPath(roundedRect: CGRect(x: cx - h, y: cy - a / 2, width: h - a / 2, height: a), cornerRadius: radius).fill() }
		if c.right { UIBezierPath(roundedRect: CGRect(x: cx + a / 2, y: cy - a / 2, width: h - a / 2, height: a), cornerRadius: radius).fill() }

		UIColor(white: 1, alpha: 140 / 255).setStroke()
		vertical.lineWidth = 2
		horizontal.lineWidth = 2
		vertical.stroke()
		horizontal.stroke()

		// Arrows
		UIColor(white: 1, alpha: 200 / 255).setFill()
		let t = a * 0.28         // half the arrow's width
		let tip = h - a * 0.2    // distance from the centre to the tip
		let base = tip - t * 1.3
		arrow(CGPoint(x: cx, y: cy - tip), CGPoint(x: cx - t, y: cy - base), CGPoint(x: cx + t, y: cy - base))
		arrow(CGPoint(x: cx, y: cy + tip), CGPoint(x: cx - t, y: cy + base), CGPoint(x: cx + t, y: cy + base))
		arrow(CGPoint(x: cx - tip, y: cy), CGPoint(x: cx - base, y: cy - t), CGPoint(x: cx - base, y: cy + t))
		arrow(CGPoint(x: cx + tip, y: cy), CGPoint(x: cx + base, y: cy - t), CGPoint(x: cx + base, y: cy + t))
	}

	private func arrow(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) {
		let p = UIBezierPath()
		p.move(to: p1)
		p.addLine(to: p2)
		p.addLine(to: p3)
		p.close()
		p.fill()
	}

	private func drawFire(_ c: TouchControls) {
		let r = c.fireRadius
		let circle = UIBezierPath(ovalIn: CGRect(x: c.fireCentre.x - r, y: c.fireCentre.y - r, width: 2 * r, height: 2 * r))
		UIColor(red: 1, green: 60 / 255, blue: 60 / 255, alpha: (c.fire ? 170 : 90) / 255).setFill()
		circle.fill()
		UIColor(red: 1, green: 200 / 255, blue: 200 / 255, alpha: 170 / 255).setStroke()
		circle.lineWidth = 2
		circle.stroke()

		let font = UIFont.boldSystemFont(ofSize: r * 0.42)
		let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 1, alpha: 230 / 255)]
		let text = "FIRE" as NSString
		let size = text.size(withAttributes: attrs)
		text.draw(at: CGPoint(x: c.fireCentre.x - size.width / 2, y: c.fireCentre.y - size.height / 2), withAttributes: attrs)
	}
}
