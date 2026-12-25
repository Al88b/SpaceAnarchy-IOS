import CoreGraphics
import Foundation

/// Space Anarchy: the game's rules and drawing, ported from the Android
/// version (Game.java in SpaceAnarchy-Android), which in turn follows the
/// C++/SDL2 original. Names, numbers and timings are the same, so all three
/// play alike.
///
/// The game always works on a 1280x720 screen and runs its logic 60 times a
/// second; GameViewController scales the picture to fit the phone.
final class Game {
	// ---- Constants ----
	static let screenWidth = 1280
	static let screenHeight = 720
	static let fps = 60

	private static let playerSpeed: Float = 4
	private static let playerBulletSpeed: Float = 16
	private static let alienBulletSpeed: Float = 8
	private static let sidePlayer = 0
	private static let sideAlien = 1
	private static let glyphHeight = BitmapFont.glyphHeight
	private static let glyphWidth = BitmapFont.glyphWidth
	private static let numHighscores = 8
	private static let maxScoreNameLength = 16

	private enum Align { case left, centre, right }

	// Bat-wing sprite sheets: 480x1200, wings up in the top half and wings
	// down in the bottom half. The head sits 108px higher in the bottom half,
	// so each frame is cut from a different y to keep the head still.
	private static let batFrameW = 480
	private static let batFrameH = 456
	private static let batFrameY = [139, 631]
	private static let batScale: Float = 1.5     // file pixels per screen pixel
	private static let bossBatScale: Float = 1.0 // the boss is drawn bigger
	private static let batFlapMs = 150

	// ---- Boss ----
	private static let bossHealth = 60
	private static let bossSpeedX: Float = 3
	private static let bossSpeedY: Float = 4

	// ---- Wave timings (ms since the stage started) ----
	private static let wave1Start = 5000, wave1End = 15000
	private static let wave2Start = wave1End + 5000, wave2End = wave2Start + 10000 // Charles
	private static let wave3Start = wave2End + 5000, wave3End = wave3Start + 10000 // Je
	private static let wave4Start = wave3End + 5000, wave4End = wave4Start + 10000 // Bush
	private static let wave5Start = wave4End + 5000, wave5End = wave5Start + 10000 // RM
	private static let wave6Start = wave5End + 5000, wave6End = wave6Start + 10000 // Paaf
	private static let bossSpawnMs = wave6End + 5000                                // 95s

	// The LOSER screen stays up for 7 seconds, with FIRE disabled throughout
	private static let loseScreenFrames = fps * 7
	private static let winScreenFrames = fps * 10

	private static let titleScrollSpeed = 3
	private static let titleScrollText =
		"PRESS FIRE TO PLAY!          "
		+ "PROGRAMMING, GRAPHICS AND SOUND BY KRYPTON 85          "
		+ "USE THE D-PAD TO MOVE AND THE FIRE BUTTON TO SHOOT, "
		+ "OR PLUG IN A JOYPAD, BUTTON A TO FIRE          "
		+ "PRESS FIRE TO PLAY!"

	enum State { case title, highscore, game, enterHighscore }

	/// What an entity looks like.
	enum Kind: Equatable {
		case player, playerBullet, alienBullet, bossBullet, points
		/// Enemy wave 0-5: Trump, Charles, Je, Bush, RM, Paaf
		case bat(Int)
		case boss
	}

	/// A ship, bullet, enemy or points pod (Laser in the C++ version).
	final class Entity {
		var x: Float = 0, y: Float = 0, dx: Float = 0, dy: Float = 0
		var w = 0, h = 0
		var health = 0, reload = 0, side = 0
		var kind: Kind = .player
		var flapPhase = 0 // so the bats don't all flap in step
	}

	struct Explosion {
		var x: Float, y: Float, dx: Float, dy: Float
		var colour: Int // index into the four explosion colours
		var a: Int
	}

	final class Highscore {
		var recent = false
		var score = 0
		var name = ""
	}

	private let input: Input
	private let audio: Audio
	private let defaults = UserDefaults.standard

	// ---- Pictures ----
	private let background: CGImage
	private let playerImage, playerBulletImage, alienBulletImage, bossBulletImage, pointsImage: CGImage
	private let hudShip: CGImage
	private let titleSpace, titleAnarchy: CGImage
	private var batFrames: [[CGImage]] = []  // [wave][frame], already scaled down
	private var bossFrames: [CGImage] = []
	private var explosionImages: [CGImage] = []
	private let font: BitmapFont
	private var currentEnemy = 0

	// ---- Stage ----
	private var fighters: [Entity] = []
	private var bullets: [Entity] = []
	private var explosions: [Explosion] = []
	private var pointsPods: [Entity] = []
	private var score = 0

	private var player: Entity?
	private var boss: Entity?
	private var bossSpawned = false, bossEntering = false
	private var bossTurnTimer = 0

	private(set) var state = State.title
	private var lives = 5
	private var enemySpawnTimer = 0, stageResetTimer = 0
	private var makeEnemies = false
	private var bulletsFlipped = false // last alien bullet went right: bullets are drawn mirrored

	private var frames = 0          // every update, for animation
	private var playMs = 0          // time spent playing, for the waves (stops while paused)
	private var gameStartMs = -1
	private var destroySoundPlayed = false, bossWarningPlayed = false

	// Where the player was when the last life was lost, so the next life can
	// carry on from there: time into the waves (ms) and the ship's position
	private var deathElapsed = 0
	private var deathX: Float = 0, deathY: Float = 0

	private var winTimer = 0, loseTimer = 0, fireLock = 0
	private var paused = false

	// Menus only start a game on a new press of FIRE, so a finger still on
	// the button from the game that just ended doesn't start another
	private var fireArmed = true

	// ---- Title and high scores ----
	private var highscores: [Highscore] = []
	private var newHighscore: Highscore?
	private var cursorBlink = 0, reveal = 0, timeout = 0
	private var titleScrollX = Game.screenWidth
	private var scrollingOffset = 0
	private var inputText = ""
	private var keyBackspace = false, keyReturn = false

	init(input: Input, audio: Audio) {
		self.input = input
		self.audio = audio

		// The background is drawn 720 high, so keep just that part
		let space = Images.load("space")
		background = Images.crop(space, CGRect(x: 0, y: 0, width: space.width, height: min(space.height, Game.screenHeight)))

		playerImage = Images.load("player")
		playerBulletImage = Images.load("playerBullet")
		alienBulletImage = Images.load("alienBullet")
		bossBulletImage = Images.load("mhMissile")
		pointsImage = Images.load("points")
		hudShip = Images.redraw(playerImage, width: 48, height: 25) ?? playerImage
		titleSpace = Images.load("sdl2")
		titleAnarchy = Images.load("shooter")
		font = BitmapFont(atlas: Images.load("font"))

		let enemyW = Int(Float(Game.batFrameW) / Game.batScale)
		let enemyH = Int(Float(Game.batFrameH) / Game.batScale)
		for name in ["TrumpBatWings", "CharlesBatWings", "JeBatWings", "BushBatWings", "RMBatWings", "PaafBatWings"] {
			let sheet = Images.load(name)
			batFrames.append(Game.batFrameY.map {
				Images.crop(sheet, CGRect(x: 0, y: $0, width: Game.batFrameW, height: Game.batFrameH),
				            scaledTo: CGSize(width: enemyW, height: enemyH))
			})
		}
		let bossSheet = Images.load("BossBatWings")
		bossFrames = Game.batFrameY.map {
			Images.crop(bossSheet, CGRect(x: 0, y: $0, width: Game.batFrameW, height: Game.batFrameH))
		}

		// Explosions come in four colours (the C++ version tints one picture)
		let explosion = Images.load("explosion")
		explosionImages = [(255, 0, 0), (255, 128, 0), (255, 255, 0), (255, 255, 255)].map {
			$0 == (255, 255, 255) ? explosion : Images.tinted(explosion, r: $0.0, g: $0.1, b: $0.2)
		}

		initHighscoreTable()
		loadHighscores()
		timeout = Game.fps * 5
		resetStage()
	}

	// =================================================================
	// What the touch controls should show
	// =================================================================

	var controlMode: TouchControls.Mode {
		switch state {
		case .game:
			if loseTimer > 0 || winTimer > 0 { return .none }
			return paused ? .menu : .play
		case .enterHighscore:
			return .none
		default:
			return .menu
		}
	}

	/// The app went into the background: pause a game in progress.
	func onAppPause() {
		if state == .game && winTimer == 0 && loseTimer == 0 && lives > 0 {
			paused = true
			fireArmed = false
		}
	}

	// =================================================================
	// One frame of logic (the main loop in main.cpp)
	// =================================================================

	func update() {
		frames += 1

		audio.setMusic(state == .game ? (boss != nil ? Audio.musBoss : Audio.musGame) : Audio.musHighscore)

		// Scroll the background
		scrollingOffset -= 1
		if scrollingOffset < -background.width {
			scrollingOffset = 0
		}

		switch state {
		case .title:
			logicTitle()

		case .game:
			if paused {
				if menuFire() { paused = false }
				break
			}
			playMs += 1000 / Game.fps + (frames % 3 == 0 ? 1 : 0) // 16.67ms a frame
			if lives <= 0 { startLoseScreen() }
			if loseTimer == 0 { runEnemies() }
			logic()

		case .highscore:
			logicScores()
			if menuFire() {
				startNewGame()
			} else if newHighscore != nil {
				state = .enterHighscore
			}

		case .enterHighscore:
			readNameInput()
			doNameInput()
			cursorBlink += 1
			if cursorBlink >= Game.fps { cursorBlink = 0 }
			if newHighscore == nil {
				state = .highscore
				timeout = Game.fps * 5
				fireArmed = false
			}
		}

		// Taps and typing only matter on the name screen
		if state != .enterHighscore {
			input.taps.removeAll()
			input.typed.removeAll()
		}
	}

	func draw(_ c: Canvas) {
		// The PC version clears to white and draws the background twice, side
		// by side, scrolling left
		c.fill(CGRect(x: 0, y: 0, width: Game.screenWidth, height: Game.screenHeight), CGColor(red: 1, green: 1, blue: 1, alpha: 1))
		c.draw(background, x: scrollingOffset, y: 0)
		c.draw(background, x: scrollingOffset + background.width, y: 0)

		switch state {
		case .title:
			drawTitle(c)
		case .game:
			drawGame(c)
			if paused {
				drawText(c, Game.screenWidth / 2, 300, 255, 255, 255, .centre, "PAUSED")
				drawText(c, Game.screenWidth / 2, 360, 255, 255, 255, .centre, "PRESS FIRE TO CARRY ON")
			}
		case .highscore:
			if newHighscore != nil { drawNameInput(c) } else { drawHighscores(c) }
		case .enterHighscore:
			if newHighscore != nil { drawNameInput(c) }
		}
	}

	/// FIRE on a menu: only a fresh press counts.
	private func menuFire() -> Bool {
		if !inputFire() {
			fireArmed = true
			return false
		}
		if !fireArmed { return false }
		fireArmed = false
		return true
	}

	// =================================================================
	// Playing
	// =================================================================

	private func logic() {
		if winTimer > 0 {
			doExplosions()
			winTimer -= 1
			if winTimer <= 0 { winGame() }
			return
		}

		if loseTimer > 0 {
			doExplosions()
			loseTimer -= 1
			if loseTimer <= 0 { loseGame() }
			return
		}

		doPlayer()
		doEnemies()
		doFighters()
		doBoss()
		doBullets()
		if makeEnemies { spawnEnemies() }
		clipPlayer()

		if player == nil {
			stageResetTimer -= 1
			if stageResetTimer <= 0 { respawnPlayer() }
		}

		doExplosions()
		doPointsPods()
	}

	private func drawGame(_ c: Canvas) {
		drawBullets(c)
		drawFighters(c)
		drawBoss(c)
		drawExplosions(c)
		drawHud(c)

		// Cakes go down before the WINNER / LOSER text so they never cover it
		drawPointsPods(c)

		let smallY = Game.screenHeight / 2 + Game.glyphHeight / 2 + 8
		let lineGap = Game.glyphHeight + 4

		if winTimer > 0 {
			// Giant red WINNER! across the top
			drawSmallText(c, Game.screenWidth / 2, 48, 255, 0, 0, .centre, 9.0, "WINNER!")
			drawSmallText(c, Game.screenWidth / 2, smallY, 255, 255, 255, .centre, 1.0,
			              "THE NEW WORLD ORDER HAS BEEN SMASHED")
			drawSmallText(c, Game.screenWidth / 2, smallY + lineGap, 255, 255, 255, .centre, 1.0,
			              "PEACE LOVE AND ANARCHY WILL REIGN IN THE SOLAR SYSTEM FOR MILLENEA!")
			drawSmallText(c, Game.screenWidth / 2, smallY + 2 * lineGap, 255, 255, 255, .centre, 1.0,
			              "NOW GO FIGHT THE TALIBAN AND THE RUSSIANS")
		}

		if loseTimer > 0 {
			// Giant green LOSER
			drawSmallText(c, Game.screenWidth / 2, 48, 0, 255, 0, .centre, 9.0, "LOSER")
			drawSmallText(c, Game.screenWidth / 2, smallY, 255, 255, 255, .centre, 1.0,
			              "THE NEW WORLD ORDER HAS VAPORISED ALL THE PUNKS, HIPPIES AND RAVERS.")
			drawSmallText(c, Game.screenWidth / 2, smallY + lineGap, 255, 255, 255, .centre, 1.0,
			              "MISERY WILL REIGN IN THE SOLAR SYSTEM FOR MILLENNIA")
		}
	}

	private func image(for e: Entity) -> CGImage {
		switch e.kind {
		case .player: return playerImage
		case .playerBullet: return playerBulletImage
		case .alienBullet: return alienBulletImage
		case .bossBullet: return bossBulletImage
		case .points: return pointsImage
		case .bat(let wave): return batFrames[wave][flapFrame(e)]
		case .boss: return bossFrames[flapFrame(e)]
		}
	}

	private func flapFrame(_ e: Entity) -> Int {
		((frames * 1000 / Game.fps + e.flapPhase) / Game.batFlapMs) % 2
	}

	private func initPlayer() {
		let p = Entity()
		p.health = 1
		p.x = 100
		p.y = 100
		p.kind = .player
		p.w = playerImage.width
		p.h = playerImage.height
		p.side = Game.sidePlayer
		player = p
		fighters.append(p)
	}

	private func doFighters() {
		for e in fighters {
			e.x += e.dx
			e.y += e.dy
			if e !== player && e.x < Float(-e.w) {
				e.health = 0
			}
		}
		if let p = player, p.health <= 0 {
			player = nil
		}
		fighters.removeAll { $0.health <= 0 }
	}

	private func spawnEnemies() {
		enemySpawnTimer -= 1
		guard enemySpawnTimer <= 0 else { return }

		let enemy = Entity()
		enemy.x = Float(Game.screenWidth)
		enemy.y = Float(Int.random(in: 0..<Game.screenHeight))
		enemy.kind = .bat(currentEnemy)
		// Size of one animation frame on screen, not the whole sheet
		enemy.w = Int(Float(Game.batFrameW) / Game.batScale)
		enemy.h = Int(Float(Game.batFrameH) / Game.batScale)
		enemy.flapPhase = Int.random(in: 0..<(Game.batFlapMs * 2))

		enemy.dx = -Float(2 + Int.random(in: 0..<4))
		enemy.dy = Float(-100 + Int.random(in: 0..<200)) / 100

		enemy.side = Game.sideAlien
		enemy.health = 1
		enemy.reload = Game.fps * (1 + Int.random(in: 0..<3))

		fighters.append(enemy)
		enemySpawnTimer = 30 + Int.random(in: 0..<Game.fps)
	}

	private func drawFighters(_ c: Canvas) {
		for e in fighters {
			c.draw(image(for: e), x: Int(e.x), y: Int(e.y))
		}
	}

	private func doPlayer() {
		guard let p = player else { return }

		p.dx = 0
		p.dy = 0

		if p.reload > 0 { p.reload -= 1 }

		if input.up { p.dy = -Game.playerSpeed }
		if input.down { p.dy = Game.playerSpeed }
		if input.left { p.dx = -Game.playerSpeed }
		if input.right { p.dx = Game.playerSpeed }

		if inputFire() && p.reload <= 0 {
			fireBullet(p)
			audio.playSound(Audio.sndPlayerFire, Audio.chPlayer)
		}
	}

	private func inputFire() -> Bool {
		// FIRE does nothing while the LOSER screen is showing
		loseTimer <= 0 && input.fire
	}

	private func doBullets() {
		for b in bullets {
			b.x += b.dx
			b.y += b.dy
			if bulletHitFighter(b) || bulletHitBoss(b) || b.x < Float(-b.w) || b.y < Float(-b.h)
				|| b.x > Float(Game.screenWidth) || b.y > Float(Game.screenHeight) {
				b.health = 0
			}
		}
		bullets.removeAll { $0.health <= 0 }
	}

	private func fireBullet(_ p: Entity) {
		let b = Entity()
		b.x = p.x
		b.y = p.y
		b.dx = Game.playerBulletSpeed
		b.health = 1
		b.kind = .playerBullet
		b.side = Game.sidePlayer
		b.w = playerBulletImage.width
		b.h = playerBulletImage.height
		b.y += Float(p.h / 2 - b.h / 2)
		bullets.append(b)

		p.reload = 8
	}

	private func drawBullets(_ c: Canvas) {
		for b in bullets {
			// Drawn mirrored when the last alien shot went right, as on PC
			c.draw(image(for: b), x: Int(b.x), y: Int(b.y), flipped: bulletsFlipped)
		}
	}

	private func bulletHitFighter(_ b: Entity) -> Bool {
		for e in fighters where e.health > 0 && e.side != b.side
			&& Game.collision(b.x, b.y, b.w, b.h, e.x, e.y, e.w, e.h) {
			b.health = 0
			e.health = 0
			addExplosions(Int(e.x), Int(e.y), 32)

			if e === player {
				audio.playSound(Audio.sndPlayerDie, Audio.chPlayer)
				loseLife()
			} else {
				audio.playSound(Audio.sndAlienDie, Audio.chAny)
				// Each enemy shouts or growls when it is shot down
				if case .bat(let wave) = e.kind {
					let shouts = [Audio.sndTrumpHey, Audio.sndCharlesHey, Audio.sndEpsteinGrowl,
					              Audio.sndBushHey, Audio.sndRmHey, Audio.sndEpsteinGrowl]
					audio.playSound(shouts[wave], Audio.chAny)
				}
				addPointsPod(Int(e.x + Float(e.w) / 2), Int(e.y + Float(e.h) / 2))
				score += 1
			}
			return true
		}
		return false
	}

	private static func collision(_ x1: Float, _ y1: Float, _ w1: Int, _ h1: Int,
	                              _ x2: Float, _ y2: Float, _ w2: Int, _ h2: Int) -> Bool {
		// Integer positions, as in the PC version
		let ax = Int(x1), ay = Int(y1), bx = Int(x2), by = Int(y2)
		return max(ax, bx) < min(ax + w1, bx + w2) && max(ay, by) < min(ay + h1, by + h2)
	}

	private func resetStage() {
		fighters.removeAll()
		bullets.removeAll()
		explosions.removeAll()
		pointsPods.removeAll()

		boss = nil
		bossSpawned = false

		initPlayer()

		enemySpawnTimer = 0
		stageResetTimer = Game.fps * 2
		gameStartMs = -1
		destroySoundPlayed = false
		bossWarningPlayed = false
		winTimer = 0
		loseTimer = 0
	}

	/// Takes a life and remembers where the player got to.
	private func loseLife() {
		lives -= 1

		deathElapsed = playMs - gameStartMs
		if let p = player {
			deathX = p.x
			deathY = p.y
		}
	}

	/// Starts the next life from where the last one ended: same point in the
	/// waves, same ship position, and the boss keeps the damage it has taken.
	/// (startNewGame() still begins from the first wave.)
	private func respawnPlayer() {
		let bossHealth = boss?.health ?? Game.bossHealth

		resetStage()

		gameStartMs = playMs - deathElapsed

		// Don't repeat announcements the player has already heard
		destroySoundPlayed = deathElapsed >= Game.wave1Start - 2000
		bossWarningPlayed = deathElapsed >= Game.bossSpawnMs - 1000

		guard let p = player else { return }
		p.x = min(deathX, Float(Game.screenWidth - p.w))
		p.y = deathY

		if deathElapsed >= Game.bossSpawnMs {
			spawnBoss()
			boss?.health = bossHealth
			bossSpawned = true

			// The boss flies back in from the right and is deadly to touch,
			// so start the player in the left half, clear of it
			p.x = min(p.x, Float(Game.screenWidth / 2 - p.w))
		}
	}

	private func doEnemies() {
		for e in fighters where e !== player {
			e.y = min(max(e.y, 0), Float(Game.screenHeight - e.h))

			if player != nil {
				e.reload -= 1
				if e.reload <= 0 {
					fireAlienBullet(e)
					audio.playSound(Audio.sndAlienFire, Audio.chAlienFire)
				}
			}
		}
	}

	private func fireAlienBullet(_ e: Entity) {
		guard let p = player else { return }
		let b = Entity()
		b.x = e.x
		b.y = e.y
		b.health = 1
		let isBoss = e === boss
		b.kind = isBoss ? .bossBullet : .alienBullet
		let img = isBoss ? bossBulletImage : alienBulletImage
		b.side = Game.sideAlien
		b.w = img.width
		b.h = img.height

		b.x += Float(e.w / 2 - b.w / 2)
		b.y += Float(e.h / 2 - b.h / 2)

		// Aim at the middle of the player
		let (sx, sy) = Game.calcSlope(Int(p.x) + p.w / 2, Int(p.y) + p.h / 2, Int(e.x), Int(e.y))
		b.dx = sx * Game.alienBulletSpeed
		b.dy = sy * Game.alienBulletSpeed
		bullets.append(b)

		e.reload = Int.random(in: 0..<Game.fps) * 2

		bulletsFlipped = b.dx >= 1
	}

	private static func calcSlope(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int) -> (Float, Float) {
		let steps = max(abs(x1 - x2), abs(y1 - y2))
		if steps == 0 { return (0, 0) }
		return (Float(x1 - x2) / Float(steps), Float(y1 - y2) / Float(steps))
	}

	private func clipPlayer() {
		guard let p = player else { return }
		if p.x < 0 { p.x = 0 }
		if p.y < 0 { p.y = 0 }
		if p.x > Float(Game.screenWidth) { p.x = Float(Game.screenWidth) }
		if p.y > Float(Game.screenHeight - p.h) { p.y = Float(Game.screenHeight - p.h) }
	}

	private func doExplosions() {
		for i in explosions.indices {
			explosions[i].x += explosions[i].dx
			explosions[i].y += explosions[i].dy
			explosions[i].a -= 1
		}
		explosions.removeAll { $0.a <= 0 }
	}

	private func addExplosions(_ x: Int, _ y: Int, _ num: Int) {
		for _ in 0..<num {
			explosions.append(Explosion(
				x: Float(x + Int.random(in: 0..<32) - Int.random(in: 0..<32)),
				y: Float(y + Int.random(in: 0..<32) - Int.random(in: 0..<32)),
				dx: Float(Int.random(in: 0..<10) - Int.random(in: 0..<10)) / 10,
				dy: Float(Int.random(in: 0..<10) - Int.random(in: 0..<10)) / 10,
				colour: Int.random(in: 0..<4),
				a: Int.random(in: 0..<Game.fps) * 3))
		}
	}

	private func drawExplosions(_ c: Canvas) {
		// Additive blending, tinted and faded, as in the PC version
		for e in explosions {
			c.drawAdditive(explosionImages[e.colour], x: Int(e.x), y: Int(e.y),
			               alpha: CGFloat(min(255, max(0, e.a))) / 255)
		}
	}

	private func drawHud(_ c: Canvas) {
		drawText(c, 10, 10, 255, 255, 255, .left, String(format: "SCORE: %03d", score))

		// LIVES: followed by one small ship per life left
		let livesY = 10 + Game.glyphHeight + 8
		drawText(c, 10, livesY, 255, 255, 255, .left, "LIVES:")

		let shipX = 10 + 6 * Game.glyphWidth + 10
		let shipY = livesY + (Game.glyphHeight - hudShip.height) / 2
		for i in 0..<min(max(lives, 0), 5) {
			c.draw(hudShip, x: shipX + i * (hudShip.width + 6), y: shipY)
		}

		if score < highscores[0].score {
			drawText(c, Game.screenWidth - 10, 10, 255, 255, 255, .right, String(format: "HIGHSCORE: %03d", highscores[0].score))
		} else {
			drawText(c, Game.screenWidth - 10, 10, 0, 255, 0, .right, String(format: "HIGHSCORE: %03d", score))
		}
	}

	private func doPointsPods() {
		for e in pointsPods {
			if e.x < 0 { e.x = 0; e.dx = -e.dx }
			if e.x + Float(e.w) > Float(Game.screenWidth) { e.x = Float(Game.screenWidth - e.w); e.dx = -e.dx }
			if e.y < 0 { e.y = 0; e.dy = -e.dy }
			if e.y + Float(e.h) > Float(Game.screenHeight) { e.y = Float(Game.screenHeight - e.h); e.dy = -e.dy }

			e.x += e.dx
			e.y += e.dy

			if let p = player, Game.collision(e.x, e.y, e.w, e.h, p.x, p.y, p.w, p.h) {
				e.health = 0
				score += 1
				audio.playSound(Audio.sndPoints, Audio.chPoints)
			}

			e.health -= 1
		}
		pointsPods.removeAll { $0.health <= 0 }
	}

	private func addPointsPod(_ x: Int, _ y: Int) {
		let e = Entity()
		e.x = Float(x)
		e.y = Float(y)
		e.dx = -Float(Int.random(in: 0..<5))
		e.dy = Float(Int.random(in: 0..<5) - Int.random(in: 0..<5))
		e.health = Game.fps * 10
		e.kind = .points
		e.w = pointsImage.width
		e.h = pointsImage.height
		e.x -= Float(e.w / 2)
		e.y -= Float(e.h / 2)
		pointsPods.append(e)
	}

	private func drawPointsPods(_ c: Canvas) {
		for e in pointsPods where e.health > Game.fps * 2 || e.health % 12 < 6 {
			// Blinks for the last two seconds before it disappears
			c.draw(pointsImage, x: Int(e.x), y: Int(e.y))
		}
	}

	private func runEnemies() {
		if gameStartMs < 0 { gameStartMs = playMs }
		let elapsed = playMs - gameStartMs

		if !destroySoundPlayed && elapsed >= Game.wave1Start - 2000 {
			audio.playSound(Audio.sndDestroyEnemies, Audio.chAny)
			destroySoundPlayed = true
		}

		let waves = [(Game.wave1Start, Game.wave1End), (Game.wave2Start, Game.wave2End),
		             (Game.wave3Start, Game.wave3End), (Game.wave4Start, Game.wave4End),
		             (Game.wave5Start, Game.wave5End), (Game.wave6Start, Game.wave6End)]
		let active = waves.firstIndex { elapsed >= $0.0 && elapsed < $0.1 }
		makeEnemies = active != nil
		// Wave 1: Trump, 2: Charles, 3: Je, 4: Bush, 5: RM, 6: Paaf
		currentEnemy = active ?? 0

		if !bossWarningPlayed && elapsed >= Game.bossSpawnMs - 1000 {
			audio.playSound(Audio.sndGetTony, Audio.chAny)
			bossWarningPlayed = true
		}

		if elapsed >= Game.bossSpawnMs && !bossSpawned {
			spawnBoss()
			bossSpawned = true
		}

		// Clear leftover enemies in the gaps after each wave
		if !makeEnemies && elapsed >= Game.wave1End {
			for e in fighters where e !== player {
				e.health = 0
			}
		}
	}

	// ---- Boss ----

	private func spawnBoss() {
		let b = Entity()
		b.kind = .boss
		b.w = Int(Float(Game.batFrameW) / Game.bossBatScale)
		b.h = Int(Float(Game.batFrameH) / Game.bossBatScale)

		// Start just off the right edge, vertically centred, and fly in
		b.x = Float(Game.screenWidth)
		b.y = Float(Game.screenHeight) / 2 - Float(b.h) / 2
		b.dx = -Game.bossSpeedX
		b.dy = 0
		bossEntering = true

		b.health = Game.bossHealth
		b.side = Game.sideAlien
		b.reload = Game.fps * 2
		boss = b
	}

	private func doBoss() {
		guard let b = boss else { return }

		b.x += b.dx
		b.y += b.dy

		// It strafes around the right half of the screen
		let minX = Float(Game.screenWidth / 2)
		let maxX = Float(Game.screenWidth - b.w)
		let minY: Float = 0
		let maxY = Float(Game.screenHeight - b.h)

		if bossEntering {
			if b.x <= maxX - 50 {
				bossEntering = false
				b.dx = Bool.random() ? Game.bossSpeedX : -Game.bossSpeedX
				b.dy = Bool.random() ? Game.bossSpeedY : -Game.bossSpeedY
				bossTurnTimer = Game.fps + Int.random(in: 0..<(Game.fps * 2))
			}
			return
		}

		if b.x < minX { b.x = minX; b.dx = Game.bossSpeedX }
		if b.x > maxX { b.x = maxX; b.dx = -Game.bossSpeedX }
		if b.y < minY { b.y = minY; b.dy = Game.bossSpeedY }
		if b.y > maxY { b.y = maxY; b.dy = -Game.bossSpeedY }

		// Every 1-3 seconds, randomly change direction
		bossTurnTimer -= 1
		if bossTurnTimer <= 0 {
			if Bool.random() { b.dx = -b.dx }
			if Bool.random() { b.dy = -b.dy }
			bossTurnTimer = Game.fps + Int.random(in: 0..<(Game.fps * 2))
		}

		if player != nil {
			b.reload -= 1
			if b.reload <= 0 {
				fireAlienBullet(b)
				audio.playSound(Audio.sndAlienFire, Audio.chAlienFire)
				b.reload = Game.fps / 2 + Int.random(in: 0..<Game.fps)
			}
		}

		// Ramming the boss kills the player
		if let p = player, p.health > 0, Game.collision(p.x, p.y, p.w, p.h, b.x, b.y, b.w, b.h) {
			p.health = 0
			addExplosions(Int(p.x), Int(p.y), 32)
			audio.playSound(Audio.sndPlayerDie, Audio.chPlayer)
			loseLife()
		}
	}

	private func bulletHitBoss(_ bullet: Entity) -> Bool {
		guard let b = boss, bullet.side == Game.sidePlayer,
		      Game.collision(bullet.x, bullet.y, bullet.w, bullet.h, b.x, b.y, b.w, b.h) else { return false }

		bullet.health = 0
		b.health -= 1
		addExplosions(Int(bullet.x), Int(bullet.y), 4) // small "hit" spark

		if b.health <= 0 {
			let cx = Int(b.x + Float(b.w) / 2), cy = Int(b.y + Float(b.h) / 2)
			addExplosions(cx, cy, 96)
			audio.playSound(Audio.sndAlienDie, Audio.chAny)
			addPointsPod(cx, cy)
			score += 10
			boss = nil
			winTimer = Game.winScreenFrames
		}
		return true
	}

	private func drawBoss(_ c: Canvas) {
		guard let b = boss else { return }

		c.draw(image(for: b), x: Int(b.x), y: Int(b.y))

		// Health bar above the boss
		let bx = Int(b.x), by = Int(b.y) - 12
		c.fill(CGRect(x: bx, y: by, width: b.w, height: 6), CGColor(red: 80 / 255, green: 0, blue: 0, alpha: 1))
		c.fill(CGRect(x: bx, y: by, width: b.w * b.health / Game.bossHealth, height: 6),
		       CGColor(red: 1, green: 40 / 255, blue: 40 / 255, alpha: 1))
	}

	// ---- Winning and losing ----

	private func winGame() {
		addHighscore(score)
		resetStage()
		fireLock = Game.fps
		fireArmed = false

		if newHighscore != nil {
			state = .enterHighscore
		} else {
			state = .title
			timeout = Game.fps * 5
			reveal = 0
			resetTitleScroll()
		}
	}

	private func startLoseScreen() {
		if loseTimer == 0 { loseTimer = Game.loseScreenFrames }
	}

	private func loseGame() {
		addHighscore(score)
		state = .highscore
		fireArmed = false
	}

	private func startNewGame() {
		lives = 5
		score = 0
		paused = false
		resetStage()
		state = .game
	}

	// =================================================================
	// Title screen
	// =================================================================

	private func resetTitleScroll() {
		titleScrollX = Game.screenWidth
	}

	private func logicTitle() {
		if reveal < Game.screenHeight { reveal += 1 }

		// Scroll the message right to left; once it has gone, show the
		// high score table for a while
		titleScrollX -= Game.titleScrollSpeed
		if titleScrollX < -(Game.titleScrollText.utf8.count * Game.glyphWidth) {
			state = .highscore
			timeout = Game.fps * 5
			resetTitleScroll()
		}

		if fireLock > 0 {
			fireLock -= 1
		} else if menuFire() {
			startNewGame()
		}
	}

	private func drawTitle(_ c: Canvas) {
		// The SPACE logo slides down into view, then ANARCHY below it
		let h = min(reveal, titleSpace.height)
		if h > 0 {
			let part = Images.crop(titleSpace, CGRect(x: 0, y: 0, width: titleSpace.width, height: h))
			c.draw(part, x: Game.screenWidth / 2 - titleSpace.width / 2, y: 100)
		}
		c.draw(titleAnarchy, x: Game.screenWidth / 2 - titleAnarchy.width / 2, y: 250)

		drawText(c, titleScrollX, 600, 255, 255, 255, .left, Game.titleScrollText)
	}

	// =================================================================
	// High scores
	// =================================================================

	private func logicScores() {
		timeout -= 1
		if timeout <= 0 {
			state = .title
			timeout = Game.fps * 5
			reveal = 0
			resetTitleScroll()
		}
	}

	private func initHighscoreTable() {
		highscores = (0..<Game.numHighscores).map { i in
			let h = Highscore()
			h.score = Game.numHighscores - i
			h.name = "ANONYMOUS"
			return h
		}
		newHighscore = nil
		cursorBlink = 0
	}

	/// High scores are kept between games (the PC version forgets them on quit).
	private func loadHighscores() {
		for (i, h) in highscores.enumerated() where defaults.object(forKey: "score\(i)") != nil {
			h.score = defaults.integer(forKey: "score\(i)")
			h.name = defaults.string(forKey: "name\(i)") ?? h.name
		}
	}

	private func saveHighscores() {
		for (i, h) in highscores.enumerated() {
			defaults.set(h.score, forKey: "score\(i)")
			defaults.set(h.name, forKey: "name\(i)")
		}
	}

	private func addHighscore(_ newScore: Int) {
		for h in highscores { h.recent = false }
		let mine = Highscore()
		mine.score = newScore
		mine.recent = true

		// Highest first; a new score that only equals the lowest doesn't get
		// in (a stable sort keeps the new one after equal scores)
		var all = highscores + [mine]
		all = all.enumerated().sorted {
			$0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset
		}.map { $0.element }

		highscores = Array(all.prefix(Game.numHighscores))
		newHighscore = highscores.first { $0.recent }
		saveHighscores()
	}

	private func drawHighscores(_ c: Canvas) {
		drawText(c, Game.screenWidth / 2, 70, 255, 255, 255, .centre, "HIGHSCORES")

		var y = 150
		for (i, h) in highscores.enumerated() {
			let b = h.recent ? 0 : 255 // your latest score is yellow
			let name = h.name.padding(toLength: 15, withPad: " ", startingAt: 0)
			drawText(c, Game.screenWidth / 2, y, 255, 255, b, .centre,
			         "#\(i + 1). \(name) ...... " + String(format: "%03d", h.score))
			y += 50
		}

		drawText(c, Game.screenWidth / 2, 600, 255, 255, 255, .centre, "PRESS FIRE TO PLAY!")
	}

	// ---- Entering a name ----

	/// Collects this frame's typing: keyboard keys and taps on the on-screen keyboard.
	private func readNameInput() {
		inputText = String(input.typed)
		input.typed.removeAll()

		for tap in input.taps {
			oskHandlePress(Int(tap.x), Int(tap.y))
		}
		input.taps.removeAll()

		if input.backspace { keyBackspace = true; input.backspace = false }
		if input.enter { keyReturn = true; input.enter = false }
	}

	private func doNameInput() {
		guard let entry = newHighscore else { return }
		var name = entry.name

		for ch in inputText.uppercased().unicodeScalars {
			if name.count < Game.maxScoreNameLength - 1 && ch.value >= 32 && ch.value <= 90 {
				name.unicodeScalars.append(ch)
			}
		}

		if !name.isEmpty && keyBackspace {
			name.removeLast()
		}
		keyBackspace = false

		entry.name = name

		if keyReturn || input.confirm {
			if entry.name.isEmpty { entry.name = "ANONYMOUS" }
			newHighscore = nil
			saveHighscores()
		}
		keyReturn = false
	}

	// ---- On-screen keyboard for the name ----

	private static let oskKeyW = 90, oskKeyH = 60, oskGap = 10, oskTop = 300
	private enum OskType { case char, space, del, ok }
	private struct OskKey {
		let rect: CGRect
		let ch: Character
		let type: OskType
	}

	private lazy var oskKeys: [OskKey] = Game.buildOsk()
	private var oskPressed = -1, oskPressTimer = 0

	private static func buildOsk() -> [OskKey] {
		var keys: [OskKey] = []
		let rows = ["1234567890", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
		for (row, letters) in rows.enumerated() {
			let rowW = letters.count * (oskKeyW + oskGap) - oskGap
			let x = (screenWidth - rowW) / 2
			let y = oskTop + row * (oskKeyH + oskGap)
			for (i, ch) in letters.enumerated() {
				keys.append(OskKey(rect: CGRect(x: x + i * (oskKeyW + oskGap), y: y, width: oskKeyW, height: oskKeyH),
				                   ch: ch, type: .char))
			}
		}
		// Bottom row: wide SPACE, DEL, OK
		let y = oskTop + 4 * (oskKeyH + oskGap)
		let spaceW = 4 * oskKeyW + 3 * oskGap
		let bigW = 2 * oskKeyW + oskGap
		var x = (screenWidth - (spaceW + 2 * bigW + 2 * oskGap)) / 2
		keys.append(OskKey(rect: CGRect(x: x, y: y, width: spaceW, height: oskKeyH), ch: " ", type: .space))
		x += spaceW + oskGap
		keys.append(OskKey(rect: CGRect(x: x, y: y, width: bigW, height: oskKeyH), ch: " ", type: .del))
		x += bigW + oskGap
		keys.append(OskKey(rect: CGRect(x: x, y: y, width: bigW, height: oskKeyH), ch: " ", type: .ok))
		return keys
	}

	private func oskHandlePress(_ x: Int, _ y: Int) {
		let p = CGPoint(x: x, y: y)
		guard let i = oskKeys.firstIndex(where: { $0.rect.contains(p) }) else { return }
		let k = oskKeys[i]
		oskPressed = i
		oskPressTimer = 8 // highlight for a few frames

		switch k.type {
		case .del: keyBackspace = true
		case .ok: keyReturn = true
		default: inputText.append(k.ch)
		}
	}

	private func drawOnScreenKeyboard(_ c: Canvas) {
		for (i, k) in oskKeys.enumerated() {
			let pressed = i == oskPressed && oskPressTimer > 0
			c.fill(k.rect, pressed ? CGColor(red: 0, green: 160 / 255, blue: 0, alpha: 1)
			                       : CGColor(red: 30 / 255, green: 30 / 255, blue: 70 / 255, alpha: 1))
			c.stroke(k.rect, CGColor(red: 128 / 255, green: 1, blue: 128 / 255, alpha: 1), width: 1)

			let label: String
			switch k.type {
			case .space: label = "SPACE"
			case .del: label = "DEL"
			case .ok: label = "OK"
			case .char: label = String(k.ch)
			}
			drawText(c, Int(k.rect.midX), Int(k.rect.minY) + (Int(k.rect.height) - Game.glyphHeight) / 2,
			         255, 255, 255, .centre, label)
		}
		if oskPressTimer > 0 { oskPressTimer -= 1 }
	}

	private func drawNameInput(_ c: Canvas) {
		guard let entry = newHighscore else { return }
		drawText(c, Game.screenWidth / 2, 70, 255, 255, 255, .centre, "CONGRATULATIONS, YOU'VE GAINED A HIGHSCORE!")
		drawText(c, Game.screenWidth / 2, 120, 255, 255, 255, .centre, "ENTER YOUR NAME BELOW:")
		drawText(c, Game.screenWidth / 2, 250, 128, 255, 128, .centre, entry.name)

		if cursorBlink < Game.fps / 2 {
			let x = Game.screenWidth / 2 + (entry.name.utf8.count * Game.glyphWidth) / 2 + 5
			c.fill(CGRect(x: x, y: 250, width: Game.glyphWidth, height: Game.glyphHeight),
			       CGColor(red: 0, green: 1, blue: 0, alpha: 1))
		}

		drawOnScreenKeyboard(c)

		drawText(c, Game.screenWidth / 2, 670, 255, 255, 255, .centre, "TAP OK WHEN FINISHED")
	}

	// =================================================================
	// Text, using the bitmap font in font.png (characters ' ' to 'Z')
	// =================================================================

	private func drawText(_ c: Canvas, _ x0: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int, _ align: Align, _ text: String) {
		let bytes = Array(text.utf8)
		var x = x0
		switch align {
		case .right: x -= bytes.count * Game.glyphWidth
		case .centre: x -= (bytes.count * Game.glyphWidth) / 2
		case .left: break
		}

		// Nothing to draw if the whole line is off screen (the title scroller)
		if x > Game.screenWidth || x + bytes.count * Game.glyphWidth < 0 { return }

		let glyphs = font.glyphs(r: r, g: g, b: b)
		for ch in bytes where ch >= 32 && ch <= 90 {
			// Other characters are skipped without leaving a gap, as on PC
			if x + Game.glyphWidth >= 0 && x <= Game.screenWidth {
				let i = Int(ch) - 32
				if i < glyphs.count { c.draw(glyphs[i], x: x, y: y) }
			}
			x += Game.glyphWidth
		}
	}

	private func drawSmallText(_ c: Canvas, _ x0: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int,
	                           _ align: Align, _ scale: Float, _ text: String) {
		let w = Int(Float(Game.glyphWidth) * scale)
		let h = Int(Float(Game.glyphHeight) * scale)
		let bytes = Array(text.uppercased().utf8)
		var x = x0
		switch align {
		case .centre: x -= (bytes.count * w) / 2
		case .right: x -= bytes.count * w
		case .left: break
		}

		let glyphs = font.glyphs(r: r, g: g, b: b)
		for ch in bytes {
			if ch >= 32 && ch <= 90 {
				let i = Int(ch) - 32
				if i < glyphs.count { c.draw(glyphs[i], in: CGRect(x: x, y: y, width: w, height: h)) }
			}
			x += w
		}
	}
}
