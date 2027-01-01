# What a camera app can ask for

Any program can read the virtual cameras `/dev/video10` (rear) and `/dev/video11` (front) like a webcam. A camera app that wants more finds these files in `/run/cheip-camera`. Everything is plain text, and the group `video` may use it. `rear` below is `front` for the other camera.

| File | Written by | What |
|---|---|---|
| `rear.state` | service | what the camera can do and does; there only while someone looks |
| `rear.control` | app | what the user wants; the service empties it when someone begins to look |
| `out/` | service | finished photos |
| `focus` | app | a tap: a number that changes, then x and y from 0 to 10000 in the camera's frame |

## State

```
cheip-camera 1
can lens 1 full 1 raw 1 iso 64 3200 time 97 4000000 white 2000 10000
now iso 64 time 10000 white 2950 lens 299 dark 0 found 0
photo 1767117903000 taken
photo 1767117901000 done
end
```

- `can`: a lens that moves, photos with every pixel, raw files, and the lowest and highest ISO, time (microseconds) and white balance (kelvin).
- `now`: the values in use. `lens` goes from 0 (far) to 1000 (near), -1 without one. `dark`: a photo wants light. `found`: the camera is in focus.
- `photo`: the last ones asked for, newest first, and how far each one is: `none`, `waits`, `taken` (the phone may move again), `done` (the files are there), `failed`.

The file is replaced as a whole, so it is never half written.

## Control

Write the whole file at once, and only after the state file is there. The service reads it only when it ends with the line `end`. A line left out means automatic.

```
cheip-camera 1
ev -2
iso 400
time 0
white 5400
lens -1
peak 0
assist 1
photo 1767117901000 1 0 0 1 2 0 0 10000 10000 2026:12:30 18:05:01
end
```

| Line | Values |
|---|---|
| `ev` | -9 to 9, thirds of a stop |
| `iso` | 0 = automatic |
| `time` | microseconds, 0 = automatic |
| `white` | kelvin, 0 = automatic |
| `lens` | 0 to 1000, -1 = automatic |
| `peak` | 1 = sharp edges in orange, in the live picture |
| `assist` | 1 = the lamp may help to focus in the dark |
| `photo` | takes a photo, see below |

`photo` has these values, in this order:

1. a number that is new for each photo and not 0
2. size: 0 = 1440 x 1920, 1 = as the light allows, 2 = 2880 x 3840
3. turn, clockwise: 0, 90, 180 or 270
4. 1 = left and right the other way round, after turning. Turn and this start from the live picture, which is a mirror for the front camera: `0 0` gives a photo that looks the same
5. 1 = a raw file (DNG) as well
6. light: 0 = off, 1 = on, 2 = when it is dark
7. the part to keep: x, y, width, height in 1/10000 of the upright picture
8. the time for the file's notes

One photo is taken at a time. As soon as it is `taken` the next one may be asked for, while up to three are still being written; one more waits. The live picture goes on, with a short gap for photos with every pixel.

## Photos

`out/NUMBER.jpg`, `out/NUMBER.small.jpg` (at most 1440 a side, for a thumbnail) and `out/NUMBER.dng`. The raw file comes first: once both pictures are there the photo is complete, also when the camera is off again and there is no state file any more. The app takes them away. What is left there is deleted after a minute, and only the last four photos stay.
