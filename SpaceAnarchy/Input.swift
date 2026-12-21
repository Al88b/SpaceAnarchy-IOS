import CoreGraphics

/// Everything the player is pressing, from every input at once: the
/// on-screen D-pad and FIRE button, a keyboard, and a game controller. Each
/// direction or button counts as pressed if any of them is pressing it.
final class Input {
	/// Stick or trigger travel needed to count as pressed (8000 of 32767 on PC).
	static let deadzone: Float = 8000.0 / 32767.0

	// Keyboard
	var keyUp = false, keyDown = false, keyLeft = false, keyRight = false, keyFire = false

	// Controller
	var padUp = false, padDown = false, padLeft = false, padRight = false, padFire = false, padConfirm = false
	var axisX: Float = 0, axisY: Float = 0, rightTrigger: Float = 0

	let touch: TouchControls

	/// Letters typed on a keyboard, for the high score name.
	var typed: [Character] = []
	/// Taps on the screen, in game coordinates (1280x720), for the on-screen keyboard.
	var taps: [CGPoint] = []
	var backspace = false
	var enter = false

	init(touch: TouchControls) {
		self.touch = touch
	}

	var up: Bool { keyUp || padUp || touch.up || axisY < -Input.deadzone }
	var down: Bool { keyDown || padDown || touch.down || axisY > Input.deadzone }
	var left: Bool { keyLeft || padLeft || touch.left || axisX < -Input.deadzone }
	var right: Bool { keyRight || padRight || touch.right || axisX > Input.deadzone }

	/// FIRE: the button, Left Ctrl or Space, controller A / Cross, or the right trigger.
	var fire: Bool { keyFire || padFire || touch.fire || rightTrigger > Input.deadzone }

	/// Confirm the high score name: the controller's Menu / Start button
	/// (Return and the OK key also work).
	var confirm: Bool { padConfirm }

	/// Forget anything held, for example when the app goes into the background.
	func releaseAll() {
		keyUp = false; keyDown = false; keyLeft = false; keyRight = false; keyFire = false
		padUp = false; padDown = false; padLeft = false; padRight = false; padFire = false; padConfirm = false
		axisX = 0; axisY = 0; rightTrigger = 0
		touch.releaseAll()
	}
}
