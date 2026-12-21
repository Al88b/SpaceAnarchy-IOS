# Space Anarchy for iPhone

A side-scrolling space shooter for iPhone and iPad: the Swift port of
[Space Anarchy for Android](https://github.com/Al88b/SpaceAnarchy-Android)
(itself a port of the [PC game](https://github.com/Al88b/sidescrollingspaceshooter)),
with an on-screen D-pad and fire button.

It plays the same as the other versions: the same waves, boss, scoring,
music and sound, title screen and high score table. The game screen is
1280x720 and scales to fit any iPhone or iPad, with black bars if the shape
differs.

## Controls

| | Touch | Keyboard | Controller |
|---|---|---|---|
| Move | D-pad, bottom left (slide your thumb to change direction, diagonals work) | Arrow keys | Left stick or D-pad |
| Fire | FIRE, bottom right | Left Ctrl or Space | A / Cross, or right trigger |
| Start a game | FIRE, or tap anywhere on the title or high score screen | Left Ctrl or Space | A / Cross |
| Enter your name | Tap the on-screen keyboard, then OK | Type, then Return | Menu / Options |

You can move and fire at the same time with two fingers. The touch controls
hide while you use a keyboard or controller and come back when you touch the
screen. If you leave the app mid-game it pauses; press FIRE to carry on.
High scores are saved on the phone.

## Installing on your iPhone

`SpaceAnarchy.ipa` in the top folder of this repository is the game, ready
to install. It's rebuilt automatically whenever the app changes, so it always
matches the code beside it, and it's included when you download this
repository with **Code > Download ZIP**.

iPhones only install apps from the App Store, unless you *sideload* them
with a tool that signs the app with your own Apple ID as it installs it. You
need a computer (Windows or Mac), a USB cable, and a free Apple ID. The steps
below use **Sideloadly**; **AltStore** works too.

### First time

1. On the computer, download the ZIP from GitHub and unzip it, so you have
   `SpaceAnarchy.ipa`.
2. Install [Sideloadly](https://sideloadly.io) on the computer. On Windows,
   also install **iTunes** and **iCloud** from Apple's website (not the
   Microsoft Store versions), which Sideloadly needs to talk to the phone.
3. Connect the iPhone with a cable, unlock it, and tap **Trust** if it asks.
4. In Sideloadly, drag `SpaceAnarchy.ipa` onto the window, type your Apple
   ID's email address in the **Apple account** box, and click **Start**.
   Enter your Apple ID password and any verification code when asked; they
   go to Apple to make a signing certificate. (A spare Apple ID works fine if
   you'd rather not use your main one.)
5. On the iPhone (iOS 16 or later), turn on **Settings > Privacy & Security >
   Developer Mode**. The phone restarts; after it does, confirm **Turn On**.
6. Go to **Settings > General > VPN & Device Management**, tap your Apple ID
   under **Developer App**, and tap **Trust**.

Space Anarchy is now on your Home Screen.

### Every 7 days

Apps signed with a free Apple ID stop opening after 7 days (a paid Apple
Developer account makes it a year). To renew it, connect the phone and run
Sideloadly again with the same `.ipa` and Apple ID: the game is replaced and
your high scores are kept. AltStore can do this renewal by itself over
Wi-Fi while its helper runs on your computer.

A free Apple ID can have up to 3 sideloaded apps at once.

### Updating

Install a newer `SpaceAnarchy.ipa` the same way. It replaces the old one
and keeps your high scores.

## Publishing on the App Store

That needs the [Apple Developer Program](https://developer.apple.com/programs/)
(a yearly fee), a Mac with Xcode to sign the app (or signing set up in the
GitHub Actions build), and a review by Apple. The project is ready for it
otherwise: it has the app icon, landscape-only full-screen layout, and the
`com.al88b.spaceanarchy` bundle ID, which you would register in your
developer account.

Apple's App Review Guidelines don't allow apps that are defamatory or
mean-spirited about real people, so the enemies, who are real public
figures, may stop it being accepted. The sideloaded `.ipa` isn't reviewed.

## Building it yourself

You need a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen),
which makes the Xcode project from `project.yml`:

```
brew install xcodegen
xcodegen
open SpaceAnarchy.xcodeproj
```

In Xcode, choose your team under **Signing & Capabilities** and press **Run**
with your iPhone connected (or pick a simulator).

Every push also builds the app on GitHub Actions (**Actions** tab >
**iOS build**). The run makes the `.ipa`, commits it here as
`SpaceAnarchy.ipa`, and starts the game in the iPhone simulator to play
itself for two minutes, failing if it crashes. Pushing a tag such as
`v1.1.0` attaches `SpaceAnarchy-1.1.0.ipa` to a GitHub Release.

## Project layout

```
SpaceAnarchy.ipa              the game, ready to sideload (rebuilt by GitHub Actions)
project.yml                   XcodeGen spec for the Xcode project and Info.plist
SpaceAnarchy/
    AppDelegate.swift         app start-up and its one window
    GameViewController.swift  the game loop (60 updates a second), scaling, touch,
                              keyboard and controller input
    Game.swift                the game itself, ported from the Android version
    Canvas.swift              drawing the 1280x720 screen with Core Graphics
    TouchControls.swift       the on-screen D-pad and FIRE button
    Input.swift               touch, keyboard and controller combined
    Audio.swift               sound effects (AVAudioEngine) and music (AVAudioPlayer)
    Assets.xcassets/          app icon
    Game/                     the game's pictures, sounds and music
.github/workflows/            builds the .ipa and tests it in the simulator
```

The sounds are the same as the other versions, converted from Ogg Vorbis
(which iPhones can't play) to CAF for the effects and AAC for the music.
