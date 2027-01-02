# Changelog

## 1.4.1 (2027-01-01)

**The pointer stays in sight.**

- **The pointer is no longer lost over password dialogs.** macOS keeps some of its own windows above everything else, such as the ones that ask for a password, for your keychain or for a permission. The cat and the dot disappeared below them while the normal pointer was hidden. Now the normal pointer comes back over such a window, and the cat returns when you leave it or it closes.

## 1.4.0 (2026-12-28)

**Purrsor speaks Chinese.**

- **Simplified Chinese:** the window, the menus and the messages are available in Chinese. Purrsor follows the language of your Mac, or the one you choose under **Settings**. Thanks to [Douzi-Qishen](https://github.com/Douzi-Qishen)!
- After a very quick click, the cat no longer holds on to the dot as if you were dragging something. Also by Douzi-Qishen.

## 1.3.2 (2026-12-28)

**Pet it, or make it dizzy.**

- **Pet the cat** by rubbing the pointer back and forth, in any direction, and it purrs. **Go in circles** twice, and it gets dizzy and falls over. These replace the gentle and the hard shake, which only differed in speed and were easy to mix up. Speed doesn't matter anymore.
- Small fidgeting doesn't make the cat purr anymore.

## 1.3.1 (2026-12-25)

**Real cats, and a lighter app.**

- The meows are recordings of three real cats now, instead of being made by code. Under **Settings** you can choose one of them, or a mix of all three.
- The purr is real as well, shorter and easier to hear. Choose between a soft one and a kitten's.
- **Smoother:** once a second, Purrsor looks at which windows are on the screen. It does that in the background now, so the cat no longer has to wait for it. In a test with a scripted mouse and the cat off screen, the slowest 1% of frames took 3 to 4 milliseconds instead of 10 to 15 while the mouse was still.
- **Less memory:** about 46 MB instead of 63 in the same test, once the window is closed.
- **Less work in the window:** its animations stop when macOS reports that the window can't be seen, and the table in the playground rests when nothing on it moves. Drawing the cat takes as much work as before.

## 1.3.0 (2026-12-25)

**A cat that chases, holds on and shows its face, and a place to try it all.**

New:

- **Playground:** things to drag, read, select, click, type into and scroll, right in the app. A picture lights up whenever the cat does its trick, and buttons play the ones that are hard to cause on purpose.
- **Dragging:** the cat leaps onto what you drag and holds on with both paws. The faster you go, the longer it gets, and when you let go, so does it. It leaves text alone while you select it.
- **Chasing:** slow and fast now look different. A slow pointer is followed closely at a walk. A fast one gets away, and the cat gallops after it, faster the faster you move. As soon as you slow down, it ducks, jumps at the dot and digs its paws in where it lands. If you click before it has caught up, it leaps.
- **Settings:** three sliders for how far it falls behind, how long it stretches and how soon it turns to face you. A switch decides whether the dot is above the cat, or the cat's paw lands on the dot.
- **Look:** the dot and its edge can have any color, and the edge can be sharp, soft or left out.
- **A larger window** that can be resized. It remembers its size and place.
- **Voice:** the meow is new and comes in three kinds, a kitten, a classic one and a soft one. The purr is new as well.

Changed:

- The dot is amber with a black edge instead of red. It stays visible in every shape: in the middle of the ring over a link, and on the I-beam over text. The Mac's special pointers are black, as usual.
- When you click, the cat's paw comes down on the edge of the dot instead of below it.
- After you stop, the cat turns to face you within about a second instead of two. Until then it can still pounce forward.
- Whether it walks or runs depends on how fast you move, no longer on how large it is.

Fixed:

- A large cat at the very top of the screen could cover the dot when it sat down.

## 1.2.0 (2026-12-25)

**A window to make the cat yours, and one rule for every situation.**

New:

- **Look:** change the cat's colors, pattern, eyes, ears, tail, body, outline and size. Your pointer changes with every slider.
- **Settings:** the red dot, hiding while you type, naps, sounds, the ball of yarn, opening at login, and apps that always get the normal pointer.
- Purrsor is an app like any other while its window is open, with an icon in the Dock and menus. Close the window, and only the paw in the menu bar is left.
- The [project page](https://leoii22.com/purrsor/) lets you try the cat in your browser.

The pointer:

- The red mark now says what a click will do. It is a dot, a dot in a ring over links and buttons, and an I-beam over text. Resize arrows and other special pointers turn red as well.
- The cat keeps the same gap to the mark in every pose, at every size and next to every shape.
- The cat stays where it arrives. If you go on, it pounces on from there instead of circling around first, and only after a quiet moment does it stroll back to its usual place.

Fixed:

- The cat no longer shrinks over text, or while you scroll across it. It shrinks only while a menu is open.
- The cat and the mark disappear while you type, during a film in full screen, and wherever an app hides the pointer, in every app. Before, it depended on where the pointer was.
- Screenshots work again. The cat used to stand in the picture, and choosing a window with ⇧⌘4 took a picture of the cat instead of the window. Now it steps aside while you choose, and stays out of the picture.
- The cat no longer leaves the screen at its edges.
- While an app is starting or doesn't respond, the cat sits down with its spinner.

For developers: a character is now a description of about 20 lines. [Making a character](https://github.com/Leolty/purrsor/blob/main/docs/characters.md) shows how.

**Opening it for the first time:** Purrsor isn't notarized by Apple, so macOS blocks the first attempt. Click **Done**, then open **System Settings > Privacy & Security** and click **Open Anyway**.

## 1.1.0 (2026-12-25)

**You can now always see where you are pointing.**

- A red dot marks the pointer, and clicks land exactly on it. In 1.0.0 the cat often stood on the pointer, so you had to guess.
- The cat keeps out of the way. It runs behind the dot while you move, and when you stop it walks around the dot to wait beside it.
- To see the dot only while the cat is away from the pointer, turn off **Red dot** in the window or use the paw menu.

**Opening it for the first time:** Purrsor isn't notarized by Apple, so macOS blocks the first attempt. Click **Done**, then open **System Settings > Privacy & Security** and click **Open Anyway**.

## 1.0.0 (2026-12-25)

The first release.

- A cat replaces the mouse pointer on every display. It follows the pointer at up to 120 frames per second.
- 16 animations react to moving, clicking, dragging, scrolling, shaking, volume changes, opening apps and doing nothing.
- The cat shrinks over menus and text, and special pointers such as text cursors and resize arrows still appear.
- ⌃⌥⌘P or the menu bar brings the normal pointer back at any time, everywhere or only in particular apps.
- Black and orange cats, sizes from 50% to 200%, and a ball of yarn to play with.

**Opening it for the first time:** Purrsor isn't notarized by Apple, so macOS blocks the first attempt. Click **Done**, then open **System Settings > Privacy & Security** and click **Open Anyway**.
