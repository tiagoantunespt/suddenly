# Suddenly, it's a comic! The film

One minute, 1920 x 1080, 60 frames a second, made with [Remotion](https://www.remotion.dev). Nobody speaks: everything is said in captions, the way a comic would.

```bash
cd video && npm install
```

```bash
npm run studio
```

```bash
npm run render
```

Both write the sound first. `studio` then opens the film in a browser to look around and change things, and `render` makes `out/suddenly.mp4`. They use the Chrome on your Mac; without one, Remotion downloads its own.

On a very busy Mac two things can go wrong. Chrome may answer too late, and Remotion stops before the first frame ("got no response"); `render` then starts again by itself, twice at most. Or Chrome hands over an empty picture, one black frame in the middle of the film; `render` looks for those at the end and names them.

**Learned from** [Figma Draw](https://whatships.com/videos/figma-draw/) on What Ships: the artwork fills the frame, only small pieces of the interface float over it, and every action turns into the next shot. Nothing of theirs is used here.

**The idea.** An ordinary picture. Then, SUDDENLY, it's a comic. After that the film shows how: the frame is one Widescreen page (960 x 540, a size the app has), and it goes from blank to finished in front of you, in the order you would really do it.

**What is real.** The toys are 3D pictures made in Blender, in the place of your own photos. Everything done to them is the app's own work: the looks, the balloons, where they are placed, the sound effects, the stickers, both windows. The page is a real comic, made step by step in the app without any AI.

**The beat.** 150 beats a minute, so a beat is 24 frames and a bar is 1.6 seconds. Pictures and sound read the same clock, `src/timing.ts`: move something there and it is heard where it is seen. All music and noises are worked out in `sound/`, without samples.

| Bars  | What happens                                                                                          | Caption                              |
| ----- | ----------------------------------------------------------------------------------------------------- | ------------------------------------ |
| 1-3   | Stop motion, moonlight, sea. The cat sits, bored. A toy piano, hardly there.                          | It was an ordinary night. SUDDENLY,  |
| 4-5   | KLANG! The lamp bursts on, ink runs out from it over the picture, the band comes in.                  | It's a _comic!_                      |
| 6-7   | The name, a note for each letter. It folds up into the app's icon, and the icon opens the app.        | The comic maker for your Mac.        |
| 8-10  | A blank page. The knife goes through it three times: four panels.                                     | Cut a page into panels.              |
| 11-13 | Photos dropped one by one, each on its beat.                                                          | Drop in your pictures.               |
| 14-17 | Into one panel. Newsprint, Pop, Noir, Manga, Ink. Then the whole page runs through them.              | Give them a _look_.                  |
| 18-20 | A script is typed.                                                                                    | Write a _script_.                    |
| 21-25 | Balloons, tails, captions, all in place. The camera reads the page, then steps back to the whole app. | It _letters_ the page.               |
| 26-28 | One sound effect is pulled larger. Then one a beat, each bent its own way.                            | Make some _noise!_                   |
| 29-30 | Panel by panel.                                                                                       | _Read_ it.                           |
| 31-32 | PDF, CBZ, PNG, paper.                                                                                 | Print it. _Share_ it.                |
| 33-35 | The name again.                                                                                       | Free. Open source. Made for the Mac. |
| 36-38 | The cat has the last word. The picture closes, and the hole was the app all along.                    | Read it _again._                     |

`photos/pictures.sh` plays the making of the page in the real app and writes its pictures to `public/` again. It is only needed when the page or the app's engine change, and wants ffmpeg. With `PHOTOS=1` in front it also makes the toys again, which wants Blender and about half an hour.

Remotion is free for people and small companies. Larger ones need [a licence](https://www.remotion.dev/license).
