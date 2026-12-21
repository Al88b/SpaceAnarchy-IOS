import GameController
import UIKit

/// Runs the game: updates it 60 times a second, shows the 1280x720 picture
/// scaled to fit the screen (with black bars if the shape differs), and draws
/// the touch controls over it. Also turns touches, keys and controllers into
/// Input.
final class GameViewController: UIViewController {
	private static let step: CFTimeInterval = 1.0 / Double(Game.fps)

	private let gameLayer = CALayer()
	private let controlsView = TouchControlsView(frame: .zero)
	private let controls = TouchControls()
	private lazy var input = Input(touch: controls)
	private var audio: Audio!
	private var game: Game!
	private let canvas = Canvas()

	private var link: CADisplayLink?
	private var lastTime: CFTimeInterval = 0
	private var behind: CFTimeInterval = 0

	/// Started with "-demo" (used by the automated simulator test): the game
	/// plays itself with pretend touches.
	private let demo = ProcessInfo.processInfo.arguments.contains("-demo")
	private var demoFrame = 0

	override func loadView() {
		let v = UIView()
		v.backgroundColor = .black
		v.isMultipleTouchEnabled = true
		view = v
	}

	override func viewDidLoad() {
		super.viewDidLoad()

		gameLayer.contentsGravity = .resizeAspect
		gameLayer.magnificationFilter = .linear
		gameLayer.minificationFilter = .linear
		gameLayer.backgroundColor = UIColor.black.cgColor
		gameLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
		view.layer.addSublayer(gameLayer)

		controlsView.controls = controls
		view.addSubview(controlsView)

		audio = Audio()
		game = Game(input: input, audio: audio)

		let nc = NotificationCenter.default
		nc.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
		nc.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
	}

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		gameLayer.frame = view.bounds
		CATransaction.commit()
		controlsView.frame = view.bounds
		controls.layout(size: view.bounds.size, safe: view.safeAreaInsets)
		controlsView.forceRedraw()
	}

	override func viewDidAppear(_ animated: Bool) {
		super.viewDidAppear(animated)
		becomeFirstResponder()
		startLoop()
	}

	override func viewDidDisappear(_ animated: Bool) {
		super.viewDidDisappear(animated)
		link?.invalidate()
		link = nil
	}

	// ---- Full screen, landscape ----

	override var prefersStatusBarHidden: Bool { true }
	override var prefersHomeIndicatorAutoHidden: Bool { true }
	/// The first swipe from an edge goes to the game, not the system
	override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
	override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
	override var canBecomeFirstResponder: Bool { true }

	// ---- Lifecycle ----

	@objc private func appWillResignActive() {
		link?.isPaused = true
		input.releaseAll()
		game.onAppPause()
		audio.pause()
	}

	@objc private func appDidBecomeActive() {
		audio.resume()
		lastTime = 0
		behind = 0
		link?.isPaused = false
	}

	// ---- The game loop ----

	private func startLoop() {
		guard link == nil else { return }
		let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
		if #available(iOS 15.0, *) {
			l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
		} else {
			l.preferredFramesPerSecond = 60
		}
		l.add(to: .main, forMode: .common)
		link = l
	}

	@objc private func tick(_ l: CADisplayLink) {
		let now = l.timestamp
		if lastTime == 0 { lastTime = now - GameViewController.step }
		behind += now - lastTime
		lastTime = now
		// After a long stall, don't race to catch up
		behind = min(behind, GameViewController.step * 6)

		// A little slack so a 60Hz screen gives exactly one update a frame
		while behind >= GameViewController.step * 0.9 {
			pollController()
			if demo { demoInput() }
			game.update()
			behind -= GameViewController.step
		}

		game.draw(canvas)
		if let image = canvas.makeImage() {
			CATransaction.begin()
			CATransaction.setDisableActions(true)
			gameLayer.contents = image
			CATransaction.commit()
		}
		controlsView.refresh(mode: game.controlMode)
	}

	// ---- Touch ----

	/// Where a point on the screen is on the 1280x720 game screen.
	private func gamePoint(_ p: CGPoint) -> CGPoint {
		let size = view.bounds.size
		let scale = min(size.width / CGFloat(Game.screenWidth), size.height / CGFloat(Game.screenHeight))
		let ox = (size.width - CGFloat(Game.screenWidth) * scale) / 2
		let oy = (size.height - CGFloat(Game.screenHeight) * scale) / 2
		return CGPoint(x: (p.x - ox) / scale, y: (p.y - oy) / scale)
	}

	private func updateTouches(_ event: UIEvent?) {
		let active = (event?.allTouches ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }
		controls.update(points: active.map { $0.location(in: view) }, mode: game.controlMode)
	}

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches {
			input.taps.append(gamePoint(t.location(in: view)))
		}
		updateTouches(event)
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		updateTouches(event)
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		updateTouches(event)
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		updateTouches(event)
	}

	// ---- Keyboard ----

	override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
		var handled = false
		for p in presses {
			if let key = p.key, handleKey(key, down: true) { handled = true }
		}
		if !handled { super.pressesBegan(presses, with: event) }
	}

	override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
		var handled = false
		for p in presses {
			if let key = p.key, handleKey(key, down: false) { handled = true }
		}
		if !handled { super.pressesEnded(presses, with: event) }
	}

	override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
		pressesEnded(presses, with: event)
	}

	/// Arrow keys move, Left Ctrl or Space fires, letters and Return enter a name.
	private func handleKey(_ key: UIKey, down: Bool) -> Bool {
		switch key.keyCode {
		case .keyboardUpArrow: input.keyUp = down
		case .keyboardDownArrow: input.keyDown = down
		case .keyboardLeftArrow: input.keyLeft = down
		case .keyboardRightArrow: input.keyRight = down
		case .keyboardLeftControl: input.keyFire = down
		case .keyboardSpacebar:
			// Fire, and a space in the high score name
			input.keyFire = down
			if down { input.typed.append(" ") }
		case .keyboardReturnOrEnter, .keypadEnter:
			if down { input.enter = true }
		case .keyboardDeleteOrBackspace:
			if down { input.backspace = true }
		default:
			let chars = key.charactersIgnoringModifiers
			guard chars.count == 1, let scalar = chars.unicodeScalars.first,
			      scalar.value > 32 && scalar.value < 127, !key.modifierFlags.contains(.command) else {
				return false
			}
			if down { input.typed.append(Character(scalar)) }
		}
		// A keyboard is in use: hide the touch controls
		controls.visible = false
		return true
	}

	// ---- Game controllers ----

	private func pollController() {
		guard let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad else {
			input.padUp = false; input.padDown = false; input.padLeft = false; input.padRight = false
			input.padFire = false; input.padConfirm = false
			input.axisX = 0; input.axisY = 0; input.rightTrigger = 0
			return
		}
		input.padUp = pad.dpad.up.isPressed
		input.padDown = pad.dpad.down.isPressed
		input.padLeft = pad.dpad.left.isPressed
		input.padRight = pad.dpad.right.isPressed
		input.axisX = pad.leftThumbstick.xAxis.value
		input.axisY = -pad.leftThumbstick.yAxis.value // up is positive on iOS
		input.padFire = pad.buttonA.isPressed
		input.rightTrigger = pad.rightTrigger.value
		input.padConfirm = pad.buttonMenu.isPressed

		if input.padUp || input.padDown || input.padLeft || input.padRight || input.padFire || input.padConfirm
			|| abs(input.axisX) > Input.deadzone || abs(input.axisY) > Input.deadzone
			|| input.rightTrigger > Input.deadzone {
			controls.visible = false
		}
	}

	// ---- Self-playing demo, for the automated test ----

	private func demoInput() {
		demoFrame += 1
		// Leave the title and high score screens up for the first 30 seconds
		if demoFrame < Game.fps * 30 { return }
		// Press and release FIRE, so the menus see fresh presses
		controls.fire = demoFrame % 120 < 90
		if demoFrame % 20 == 0 {
			controls.up = Bool.random()
			controls.down = !controls.up && Bool.random()
			controls.left = Int.random(in: 0..<4) == 0
			controls.right = !controls.left && Int.random(in: 0..<4) == 0
		}
		// On the name screen, type a name and press Return
		if game.state == .enterHighscore && demoFrame % 60 == 0 {
			input.typed.append(contentsOf: "DEMO")
			input.enter = true
		}
	}
}
