<p align="center"><img src="docs/cat.webp" width="640" alt="A small black cat chases a red dot, swats at a click, meows, rolls, purrs, falls over and takes a nap."></p>

<h1 align="center">Purrsor</h1>

<p align="center"><b>Cat got your cursor.</b><br>
Purrsor turns the mouse pointer on your Mac into a red dot, with a small cat chasing it.<br>The cat swats when you click, meows when you change the volume and naps when you take a break.</p>

<p align="center"><a href="https://github.com/Leolty/purrsor/releases/latest/download/Purrsor.dmg"><b>Download for Mac</b></a> · macOS 14 or later · Apple silicon and Intel · free</p>

> [!IMPORTANT]
> **This is a replica.** The idea and the cat's design are by bitan paul ([@bitan_builds](https://x.com/bitan_builds)), who showed a cat cursor in [this post on X](https://x.com/bitan_builds/status/2136065279038029899) on December 24, 2026. The original app is called *Cat Cursor*, and they sell it at [catcursor.space](https://www.catcursor.space). If you like this cat, please support theirs.
>
> Purrsor is an independent fan project and is not connected to the original. Its code, its 3D cat and its sounds were made from scratch by studying the video in that post and the replies to it. Nothing from the original app is included.

## Installing

1. Open [Purrsor.dmg](https://github.com/Leolty/purrsor/releases/latest/download/Purrsor.dmg) and drag Purrsor to your Applications folder.
2. Open Purrsor. The first time, macOS says that it can't check the app. Click **Done**.
3. Open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

macOS asks because Purrsor isn't notarized by Apple, which requires a paid developer membership. [Apple explains the steps here](https://support.apple.com/102445). If you would rather not override the check, you can [build the app yourself](#building-it-yourself).

GitHub builds every release from the source code in this repository. To confirm that a download is one of those builds, run `gh attestation verify Purrsor.dmg --repo Leolty/purrsor`.

## Where am I pointing?

**The red dot is your pointer.** Whatever is under the dot is what you click, just as with the tip of the normal arrow. The cat is only company:

- While you move, it runs behind the dot, so that it doesn't cover what you are aiming at.
- When you stop, it walks around to the right of the dot and waits there with a paw next to it. When you click, it swats at the dot.
- Over text and at the edges of windows, the usual text cursor or resize arrow takes the dot's place.

The video in the original post hardly ever marks the pointer. When people asked for a red laser dot, the creator [replied](https://x.com/bitan_builds/status/2136257228495814715) that the app has it and that the video was only a browser showcase. If you prefer the look of the video, choose **Red Dot > Only When the Cat Is Away** in the paw menu.

## What the cat does

<p align="center"><img src="docs/window.png" width="720" alt="The Purrsor window, with a picture of each of the cat's tricks and a few settings."></p>

| When you | the cat |
| --- | --- |
| move the pointer | walks or runs after the dot |
| click | swats at it with its left paw |
| right-click | swats with its right paw |
| middle-click | swats with both |
| drag | comes along, and stretches when you stop |
| scroll | curls up and rolls |
| change the volume | meows |
| shake the pointer gently | purrs and turns around |
| shake it hard | spins until it falls over |
| open an app | sits and waits with a loading spinner |
| take a break | sits down, lies down and falls asleep |

The cat shrinks over menus and text, and it disappears while you type in a text field or watch a full-screen video.

There is also an orange cat, and a ball of yarn that you can drag around, throw and bat.

## Getting your pointer back

Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>P</kbd> anywhere, or use the paw in the menu bar. The menu can also bring back the normal pointer in particular apps, such as games.

If Purrsor quits, crashes or hangs, the normal pointer returns by itself.

## Privacy

Purrsor asks for no permissions. It reads where the pointer is, and it reads the running totals of clicks, scrolls and key presses that macOS shows to every app. It never sees which keys you press, and it doesn't record anything.

It connects to the internet only when you choose **Check for Updates**, which asks GitHub for the number of the latest release.

## Good to know

- The cat shows up in screenshots and screen recordings, because macOS sees it as a window.
- macOS has no official way for a background app to hide the pointer. Purrsor uses a system setting that Apple doesn't document. If a future macOS drops it, the normal pointer will stay visible next to the cat.

## Building it yourself

You need macOS 14 or later and Swift 6.1 or later. The Command Line Tools are enough; Xcode is not required.

```sh
git clone https://github.com/Leolty/purrsor.git
cd purrsor
scripts/build.sh          # makes build/Purrsor.app
scripts/test.sh           # runs the tests
```

## How it works

In the replies to the post, the creator describes the original as a simple 3D cat with bones that are moved by code and rendered to a sprite sheet. Purrsor uses the same idea without the sprite sheet: it draws its own 3D cat live on the GPU, up to 120 times per second. The cat can therefore face any direction and blend from any pose into any other.

- **`Sources/CatKit`** is the cat, without any windows. `Rig` and `Pose` describe the skeleton, `Clip` holds the 16 animations, and `Cat` decides what to do next. `Shader` draws the cat as one smooth shape made of blended spheres and capsules. `Voice` computes the meow and the purr.
- **`Sources/Purrsor`** is the Mac app. A transparent window that ignores clicks covers each display, and the cat moves inside it.
- **`Sources/catshot`** is a developer tool that renders stills, the app icon and the animation above. `scripts/pictures.sh` redraws them all.

Bug reports and pull requests are welcome.

## License

The code is available under the [MIT License](LICENSE). The license covers this project's own work only. It gives you no rights to the original app, its name or the design of its cat, which belong to their creator.
