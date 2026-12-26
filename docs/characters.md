# Making a character

Purrsor comes with a black cat and an orange one. Anybody else who should chase the pointer is a **description**: colors, sizes, a word to say, and, if they don't move like a cat, their own poses. Nothing else in the app has to change. The menu, the window, the sliders and the tests pick up a new character by themselves.

This fox is 20 lines long, and all of its animations come from the cat:

<p align="center"><img src="fox.webp" width="720" alt="A fox in 18 poses: standing, walking, running, sitting, sleeping, stretching, swatting, saying yip, purring, rolling and falling over."></p>

You can read all of it in [`Tests/CatKitTests/Fox.swift`](../Tests/CatKitTests/Fox.swift). It isn't in the app. It is there to prove that nothing depends on being a cat.

## In four steps

1. **Describe it.** Copy the fox to the end of [`Sources/CatKit/Pet.swift`](../Sources/CatKit/Pet.swift), give it a new `id` and `name`, and add it to `Pet.all`.
2. **Look at it.** This draws everything it does on one picture, from several sides, on light and on dark, and as small as it is next to the pointer:

   ```sh
   swift run catshot character fox fox.png
   ```

3. **Change numbers and look again** until you like it.
4. **Test it.** The tests check that it fits its frame, keeps its distance from the pointer in every pose, has a readable word and doesn't jump between poses:

   ```sh
   scripts/test.sh
   ```

Then quit Purrsor if it is running, start your version with `swift run Purrsor`, and pick your character under **Look**.

## How much work it is

| You want | You write |
| --- | --- |
| another coat, such as a grey cat with blue eyes | nothing. Use the sliders under **Look** |
| a coat that everybody gets | a `Look`: five to ten colors |
| another animal on four legs, such as a fox, a panda or a dog | a `Look` and `Proportions`: about 20 lines |
| somebody who moves differently, such as a penguin | the above, and `poses` for the 16 animations. This is most of the work |
| parts that nobody has yet, such as wings or a hat | the above, and a new shape in `Shader.swift` and `Silhouette.swift` |

## Colors: `Look`

Colors are red, green and blue from 0 to 1.

- **`fur`** is the color of everything that has no other. **`folds`** is for the thin lines where one part passes in front of another. It should stand out from the fur a little.
- **`pattern`** is `.plain`, `.tabby` or `.socks`, and **`marks`** is the color of its stripes or socks.
- **`patches`** are areas in another color. On the head and the body, a patch is an egg with a middle (`at`) and three radii (`size`). Whatever is on the left is on the right as well. On the legs and the tail, it starts at some point (`from`, 0 to 1) and goes on to the end. Later patches cover earlier ones, and there is room for 12.
- **`eyes`** have a `ring`, something `inside` it (or nothing, and the fur shows), and `lines` for when they are closed. `at` says how far to the side and how far up they are.
- **`border`** and **`outline`** are the color and the width of the outline. It is what keeps a character visible on any background, so a white one needs a dark border.

## Sizes: `Proportions`

Lengths are in cat units: a standing cat is a little over two units tall, and one unit is 40.5 points on the screen at 100%. Directions are always **forward, left, up**, seen from the part itself. The origin of the head is the middle of the skull.

Start with `Proportions()`, which is the cat, and change what is different: `skull` and `jaw`, `earRoot`, `earTip` and `earShape`, `leg`, `tail` (the last number makes it bushy), `tailLength` and `girth`. Every value has a comment in [`Proportions.swift`](../Sources/CatKit/Proportions.swift).

## Moves: `poses`

`poses` is a function that gets an animation and a moment in it, from 0 to 1, and returns a `Pose`: where the hips, the chest, the head, the four feet and the tail are, how far the eyes are open, and so on. Without one of your own, a character moves like the cat.

To change a few animations only, hand the others on:

```swift
poses: { clip, u in
    var pose = clip.pose(at: u)
    if clip == .walk { pose[.roll] += 6 * sin(u * 2 * .pi) }  // waddles
    return pose
}
```

While something is being dragged, the pose is worked out from the one for `.stretch`: the front paws reach for the pointer, and the faster it goes, the longer the body gets. There is nothing to write for that.

Animations that repeat have to end where they begin. In `.left`, `.right` and `.both` the paw should be down at `u = 0.5`: that is when it hits the pointer.

## Voice: `word`, `call` and `purr`

`word` is what appears in the bubble when the volume changes. It can use the letters A to Z, `!` and `?`. `call` and `purr` return samples. Without a `call`, a character meows in the voice that was chosen in the settings, and without a `purr`, it purrs like the cat.

## Sharing it

Pull requests with new characters are welcome. Please add a picture from `catshot character`, and only draw characters that you have the right to share.
