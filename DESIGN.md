# Sodalite2 design

The approved look for Sodalite2, a fork of Sodalite for Apple TV. It was worked out in a clickable web preview.

- **Match the feel, not the code.** The preview is a web page. Use native SwiftUI and Apple's own glass here.
- File names below were read at upstream commit 9f6cdba. Check them against the current code before editing.

## Principles

1. **The artwork stands out, not the controls.** Avoid bubble buttons and harsh borders.
2. **Few containers.** Group related controls in one bar. No container around the clock, the A–Z strip or carousel dots.
3. **No bright outlines.** Edges are a faint hairline.
4. **The selected title is the light source.** Its glow and colors reach the glass and the posters near it.
5. **Natural light.** The glow goes in every direction, fades gradually, and is never cut off in a straight line.
6. **Responsive first.** Motion never delays input. A new press interrupts any animation.
7. **Title Case for every label:** Any Year, All Genres, Mark as Watched.

## Type

- **Inter, medium weight** (about 540 on Inter's variable scale, so static Medium 500 is the nearest file).
- Inter is open source (SIL Open Font License). Bundle the font files and include the license in the app's acknowledgements.
- Weights: regular text 460 to 500, controls 540, the selected tab 590, row titles 650, large titles 720 with slightly tight letter spacing (about -0.03 em).
- **The preview's text sizes are for a monitor. Make them larger for TV.** Starting points on the 1920 x 1080 canvas: controls and tabs 26 to 28 pt, body 27 to 29, row titles 34 to 36, large titles 76 to 84, and nothing below 22.
- Define the type styles in one place. The app has more than 600 direct `.font(...)` calls, so move screens over one at a time.
- Keep a fallback to the system font for languages Inter does not cover. Do not change subtitle fonts.

## Color from artwork

- Take **two colors** from the poster: the strongest hue, and a second one clearly different from it. If there is no second hue, use the first twice.
- Method in the preview: shrink the poster to 24 x 36, sort pixels into 18 hue groups weighted by saturation and mid brightness, then take the strongest group and the next one that is at least two groups away with at least 12% of its weight.
- Clamp to a usable light: saturation at least 0.45, lightness 0.58 to 0.72.
- Posters with almost no color use neutral light: warm white `#EEE9E0` and cool gray `#AAB6CC`.
- Cache by image. Never compute on the main thread, and never hold up focus for it. Show a neutral light first, then ease to the real colors.
- `Components/ArtworkTint.swift` already reads colors from the bottom edge of backdrops for page tints. Add this as a separate reading. Do not change the existing one.

## Glow around the selected title

- Draw it on **its own layer behind the rows, never as a shadow on the card**. Rows are scroll views and clip shadows into a box.
- It follows the focused card's position, including while a row scrolls.
- Two parts:
  1. A blurred copy of the artwork, about 14% larger than the card, blur about 38, saturation 1.7, opacity 0.6. This gives each side its own color.
  2. Stacked soft shadows in the artwork's colors. Radius and opacity: 34 at 44%, 84 at 34%, 180 at 26%, 340 at 20%, 600 at 13%. The first three use color one, the last two color two.
- Fade in and out over about 0.4 s. Crossfade between titles.
- Nearby posters catch a little light on the side facing the selected one, fading with distance and gone by about 420 pt.
- If this costs frames on the Apple TV, lower it in this order: neighbor light, the two widest shadows, blur quality. Pre-rendering the blurred copy as a small image is much cheaper than a live blur.

## Selected card

- Scale 1.10 for posters and 1.06 for wide cards, with a light spring (response about 0.34 s, a slight overshoot).
- A thin ring, 2 pt, mostly white with about a third of color one. It replaces the current 4 pt accent ring (`Components/MediaFocusRing.swift`).
- Keep the dark shadow small (radius about 14), so it never shows a clipped edge.
- `Components/FocusResponse.swift` is the one place for lift, shadow and timing. Change values there, not at call sites.

## Glass

- Use Apple's own glass (`glassEffect`, `GlassEffectContainer`) for the top bar, filter bar, menus and player panels. Prefer the clearer variant where text stays readable.
- Hairline edge only. A hint of color one near the side facing the selected title.
- When bright artwork passes behind a bar, darken the glass slightly (about 40% black) so text stays readable.
- Content scrolls **under** the bars, with a soft dark fade at the top of the screen.
- Do not stack glass on glass.

## Top bar

- One slim capsule, centered: Home, Search, Library, Movies, Shows, Discover, and a gear for Settings. Icons on Home, Search and Library. Labels always visible.
- The selected tab is a soft glass droplet: faint shine along the top, a hairline edge, and a little color from the artwork below. Not a solid white pill. Focus must still be obvious from the couch.
- The droplet slides between tabs over about 0.46 s with a slight stretch.
- Clock and profile picture at the top right, without a container.
- The app already has a top bar style: `App/TopBar/TopBarShell.swift`, `TopBarItem.swift` and `TopBarMetrics.swift`. Build on it.

## Background

- The selected title's backdrop fills the screen, fading to near black (`#08080B`) toward the bottom and left.
- Two or three large, soft pools of the artwork's colors sit on top at about half strength.
- Crossfade in 0.5 to 0.7 s, starting after focus has rested about 0.1 s, so fast scrolling does not flicker.

## Settings for this look

In Settings > Appearance: Artwork Light (strength), Motion (Off, Quick, Full). Follow the system's Reduce Motion and Reduce Transparency settings.

## Pages, later phases

- **Title page:** full-screen artwork. Ratings and video, audio and size details across the top. Poster with year, rating and runtime at lower left. Logo, description, director, cast and buttons at lower right. Cast photos, episodes and More Like This below.
- **Person page:** photo, job, birth details, short biography, then titles ordered by the size of their role.
- **Library:** one filter bar (type, genre, year, length, sort, count) with glass menus. A–Z strip on the right without a container.
- **Player:** title above the bar, elapsed on the left, remaining on the right, "Ends at" time, and one menu with pages for Audio, Subtitles, Video, Episodes and Info.

## Do not change

- Playback, the player engine, seeking behavior, subtitles, and live TV.
- The iPhone, iPad and Mac layouts, unless a shared component needs it.
- The GPL license, copyright notices and credits.
