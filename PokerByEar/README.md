# Poker by Ear

Texas Hold'em for iPhone and iPad, designed for VoiceOver first. You play offline, with
play money, against one to nine computer opponents at three skill levels.

The table gestures follow THETA Poker Pro, which blind players loved and which is no longer
sold. With VoiceOver on:

- Two-finger double tap: check or call, skip to the result after folding, or next hand.
- Two-finger scrub: fold, or check when that is free.
- Three-finger swipe up: choose a raise.
- Before your turn, the same double tap or scrub chooses early.

## Run it

Needs a Mac with Xcode 16 or later. The app runs on iOS 17 or later.

1. Open `PokerByEar.xcodeproj`.
2. To run on your own device, choose your team under Signing & Capabilities and change the
   bundle identifier from `com.example.PokerByEar` to your own.
3. Press Command R.

Test VoiceOver on a real device: the Simulator has no VoiceOver.

## How it is built

- `PokerKit` is a Swift package with the rules, the computer players and every sentence the
  app speaks. It has no UI, so it can be tested anywhere with `swift test`.
- `App` is the SwiftUI layer. `GameModel` runs the table and `Announcer` talks to VoiceOver.

## Accessibility rules to keep

- The game waits for VoiceOver to finish speaking before the next opponent acts.
- Gestures never bet all your chips, or raise, without a second step.
- Controls never move or disappear, so focus is not lost. The middle button is always the
  next step.
- Each step is one announcement. Several quick ones would cut each other off.
- Anything announced can be read again, on the table or in History.
- Cards are spoken as "ace of spades", never as symbols.
- Nothing depends on colour alone, and layouts work at the largest text sizes.
