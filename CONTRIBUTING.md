# Contributing

Bug reports, ideas, new characters and pull requests are all welcome.

## Reporting a bug

[Open an issue](https://github.com/Leolty/purrsor/issues/new/choose) and say what you did, what you saw and what you expected. Your version of macOS and the app you were in help to find the cause. A screen recording helps even more, and the cat shows up in it.

## Trying it out

You need macOS 14 or later and Swift 6.1 or later. The Command Line Tools are enough.

```sh
swift run Purrsor         # starts it. Quit the installed copy first, or that one opens instead
scripts/test.sh           # runs the tests. Plain "swift test" needs Xcode
scripts/build.sh          # makes build/Purrsor.app
```

There are no dependencies, and it should stay that way. GitHub runs the tests on macOS 15 and 26, with two versions of Swift.

## Changing the cat

`catshot` draws the cat without opening a window, which is the quickest way to see a change:

```sh
swift run catshot sheet sheet.png --items idle:0:135:black,left:0.27:45:orange
```

Each item is an animation, a moment in it from 0 to 1, a direction in degrees and a character.

The project page runs the same cat in the browser. `docs/page/cat.js` is a translation of `CatKit` by hand, and `docs/page/data.js` is written by `catshot`. When the cat changes, refresh the data, or a test will remind you:

```sh
swift run -c release catshot web docs/page/data.js
```

`scripts/pictures.sh` does that as well, and redraws the pictures in the README.

## Changing the words

The app speaks English and Simplified Chinese. The English words are in the code, inside `tr("…")`, and the Chinese ones in `Sources/Purrsor/Resources/zh-Hans.lproj/Localizable.strings`. A test tells you when one is missing there.

## Adding a character

[Making a character](docs/characters.md) goes through it step by step.

## Releasing

1. Put the new number into `VERSION`, and what is new into `CHANGELOG.md`.
2. Push a tag such as `v1.2.0`. GitHub runs the tests, builds the disk image and publishes the release with that part of the changelog.
