import AVFoundation
import QuartzCore

/// Sound effects and music, the iPhone equivalent of the PC version's
/// SDL_mixer code.
///
/// Effects play on up to 8 voices at once. Like SDL_mixer's channels, some
/// effects have a voice of their own (the player's gun, the aliens' guns and
/// the points pickup), so a new shot cuts off the previous one instead of
/// piling up; the rest play on whichever voice has been quiet longest.
final class Audio {
	// Voices, as in the PC version
	static let chAny = -1
	static let chPlayer = 0
	static let chAlienFire = 1
	static let chPoints = 2

	// Sound effects
	static let sndPlayerFire = 0
	static let sndAlienFire = 1
	static let sndPlayerDie = 2
	static let sndAlienDie = 3
	static let sndPoints = 4
	static let sndDestroyEnemies = 5
	static let sndTrumpHey = 6
	static let sndCharlesHey = 7
	static let sndEpsteinGrowl = 8
	static let sndBushHey = 9
	static let sndRmHey = 10
	static let sndGetTony = 11

	private static let soundFiles = [
		"334227__jradcoolness__laser",
		"196914__dpoggioli__laser-gun",
		"245372__quaker540__hq-explosion",
		"10_Guage_Shotgun-SoundBible.com-74120584",
		"powerUpSound",
		"DestroyEnemies",
		"TrumpHey",
		"CharlesHey",
		"EpsteinGrowl",
		"BushHey",
		"rmhey",
		"GetTony",
	]

	// Music tracks
	static let musNone = -1
	static let musGame = 0
	static let musHighscore = 1
	static let musBoss = 2

	private static let musicFiles: [(String, String)] = [
		("spaceAnarchy2", "m4a"),
		("highScoreMusic", "m4a"),
		("TonyMusic", "mp3"),
	]

	private static let voices = 8
	private static let fixedVoices = 3

	private let engine = AVAudioEngine()
	private var players: [AVAudioPlayerNode] = []
	private var busyUntil: [CFTimeInterval]
	private var buffers: [AVAudioPCMBuffer?] = []

	private var music: [AVAudioPlayer?] = []
	private var currentMusic = Audio.musNone
	private var appPaused = false

	init() {
		busyUntil = Array(repeating: 0, count: Audio.voices)

		let session = AVAudioSession.sharedInstance()
		try? session.setCategory(.soloAmbient)
		try? session.setActive(true)

		for name in Audio.soundFiles {
			buffers.append(Audio.loadBuffer(name))
		}

		// All the effects share one format (44.1 kHz stereo)
		let format = buffers.compactMap { $0 }.first?.format
			?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
		for _ in 0..<Audio.voices {
			let p = AVAudioPlayerNode()
			engine.attach(p)
			engine.connect(p, to: engine.mainMixerNode, format: format)
			players.append(p)
		}
		startEngine()

		// Headphones plugged in or out, or similar, stop the engine: start again
		NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
		                                       queue: .main) { [weak self] _ in
			guard let self = self, !self.appPaused else { return }
			self.startEngine()
		}

		for (name, ext) in Audio.musicFiles {
			var player: AVAudioPlayer?
			if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Game/music") {
				player = try? AVAudioPlayer(contentsOf: url)
				player?.numberOfLoops = -1
				player?.prepareToPlay()
			}
			if player == nil {
				NSLog("SpaceAnarchy: couldn't load %@.%@", name, ext)
			}
			music.append(player)
		}
	}

	private static func loadBuffer(_ name: String) -> AVAudioPCMBuffer? {
		guard let url = Bundle.main.url(forResource: name, withExtension: "caf", subdirectory: "Game/sounds"),
		      let file = try? AVAudioFile(forReading: url),
		      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
		else {
			NSLog("SpaceAnarchy: couldn't load %@", name)
			return nil
		}
		do {
			try file.read(into: buffer)
		} catch {
			return nil
		}
		return buffer
	}

	private func startEngine() {
		if !engine.isRunning {
			do {
				try engine.start()
			} catch {
				NSLog("SpaceAnarchy: audio engine didn't start: %@", "\(error)")
			}
		}
	}

	func playSound(_ id: Int, _ channel: Int) {
		guard !appPaused, id < buffers.count, let buffer = buffers[id] else { return }
		startEngine()
		guard engine.isRunning else { return }

		let now = CACurrentMediaTime()
		var voice = channel
		if voice < 0 {
			// The voice that has been free longest
			voice = Audio.fixedVoices
			for i in Audio.fixedVoices..<Audio.voices where busyUntil[i] < busyUntil[voice] {
				voice = i
			}
		}
		let p = players[voice]
		p.stop()
		p.scheduleBuffer(buffer, completionHandler: nil)
		p.play()
		busyUntil[voice] = now + Double(buffer.frameLength) / buffer.format.sampleRate
	}

	/// Switches to a music track, starting it from the beginning, as Mix_PlayMusic does.
	func setMusic(_ track: Int) {
		guard track != currentMusic else { return }
		if currentMusic >= 0, let old = music[currentMusic] {
			old.stop()
			old.currentTime = 0
		}
		currentMusic = track
		if !appPaused, track >= 0, let p = music[track] {
			p.play()
		}
	}

	/// The app went into the background: silence everything.
	func pause() {
		appPaused = true
		for p in players { p.stop() }
		engine.pause()
		if currentMusic >= 0 { music[currentMusic]?.pause() }
	}

	/// The app came back: carry on where the music left off.
	func resume() {
		appPaused = false
		try? AVAudioSession.sharedInstance().setActive(true)
		startEngine()
		if currentMusic >= 0 { music[currentMusic]?.play() }
	}
}
