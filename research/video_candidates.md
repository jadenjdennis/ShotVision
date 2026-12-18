# Video candidates (researched Dec 16, 2026)

Nothing was downloaded. "Unverified" means only a search result was seen: no duration,
resolution, frame rate, camera stability or lighting is known. Open each before relying on it.

**Bottom line:** no found clip is shown to match the app's setup (static propped phone,
landscape, full half court, repeated shots). Your own footage is the only reliable test set.

## Licensing
- Pexels: page licence says free to use and modify, no attribution; no re-selling or
  redistributing on stock platforms. https://www.pexels.com/license/
- YouTube: assume standard YouTube licence. Downloading needs the owner's permission
  (YouTube terms forbid it otherwise). Watch only; none recommended for download.
- Wikimedia: per-file Creative Commons; check each page.

## Page-verified (Pexels). Stability: not stated on any page.
| # | Title / uploader | Length, size, fps | Setting | Category | Use and limits |
|---|---|---|---|---|---|
| 1 | [Man Shooting a Basketball](https://www.pexels.com/video/man-shooting-a-basketball-4964844/), olia danilevich | 7 s, 1080x1920, 25 | outdoor, sunny | special case | ball/pose check only; portrait |
| 2 | [Shooting A Basketball In The Hoop](https://www.pexels.com/video/shooting-a-basketball-in-the-hoop-5192151/), Pavel Danilyuk | 15 s, 1920x1080, 29.97 | outdoor | special case | ball through net; slow motion |
| 3 | [Man Shooting Basketball into the Hoop](https://www.pexels.com/video/man-shooting-basketball-into-the-hoop-5275093/), cottonbro | 4 s, 2160x4096, 25 | not clear | unsuitable | described as a dunk; portrait |
| 4 | [Man Shooting Basketball On Hoop](https://www.pexels.com/video/man-shooting-basketball-on-hoop-6249354/), Kampus | 14 s, 3840x2160, 25 | indoor | difficult | wheelchair player, indoor pose test |
| 5 | [Basketball Shooting](https://www.pexels.com/video/basketball-shooting-6077213/), KoolShooters | 5 s, 4096x2160, 50 | not stated | unsuitable | close-up, several angles |

## Unverified (YouTube unless noted). Lighting, visibility, fps, length: unknown.
| # | Title | Expected category | Why it might help |
|---|---|---|---|
| 6 | [Basketball Shoot Around Practice, body cam](https://www.youtube.com/watch?v=gTI-h_2WV3c) | unsuitable | body camera moves |
| 7 | [Late night shootaround](https://www.youtube.com/watch?v=5YFrSYhDmzs) | difficult | low light (title only); may be POV |
| 8 | [Shootaround, GoPro, Dec 2019](https://www.youtube.com/watch?v=DehANa3ldzU) | baseline? | possibly tripod outdoor |
| 9 | [Solo Shooting Workout: No Rebounder](https://www.youtube.com/watch?v=gXiYqhqUz6A) | baseline? | solo shooter; likely edited |
| 10 | [BEST Solo Shooting Workout](https://www.youtube.com/watch?v=gPoSIt5EBbU) | baseline? | solo shooter |
| 11 | [Best SOLO Basketball Workout](https://www.youtube.com/watch?v=jOJwmQEle9w) | baseline? | solo shooter |
| 12 | [Improve Your Shooting By Yourself](https://www.youtube.com/watch?v=ss10AxV3OzI) | baseline? | several zones |
| 13 | [Full Shooting Workout By Yourself](https://www.youtube.com/watch?v=pq4DdAqX3yg) | baseline? | solo shooter |
| 14 | [Shot Transformation workout](https://www.youtube.com/watch?v=eHNnFmWdKBc) | baseline? | solo drills |
| 15 | [100 Makes three-point workout](https://www.youtube.com/watch?v=qt-9UQAlvU8) | difficult? | long arcs, small ball |
| 16 | [Complete Three Point Workout](https://www.youtube.com/watch?v=IJb92lgaJrc) | difficult? | near-arc zone cases |
| 17 | [Basketball Workout in the Rain](https://www.youtube.com/watch?v=QzMZOIMpI_8) | difficult | rain, reflections |
| 18 | [30 Minute Rain Workout](https://www.youtube.com/watch?v=iwnzlpZM1Z8) | difficult | rain |
| 19 | [Around The World game](https://www.youtube.com/watch?v=Yswd7sHTx-g) | special case | many positions |
| 20 | [BSU Basketball practice (Commons, CC BY 3.0 per snippet)](https://commons.wikimedia.org/wiki/File:BSU_Basketball_Getting_Ready_For_Conference_Play.webm) | unsuitable? | edited indoor team footage |

## Proposed downloads (each needs your approval; none started)
Sizes are estimates.

| Source | Save as | Purpose | Size |
|---|---|---|---|
| Pexels #2 | `data/external/pexels-5192151.mp4` | ball and make logic near the net | under 30 MB |
| Pexels #1 | `data/external/pexels-4964844.mp4` | outdoor ball and pose check | under 15 MB |

Both are short and weak evidence; skip them if you can film today.

## Datasets (not downloaded) and model (downloaded Dec 16 with approval)
- [Ultralytics COCO `yolo11n.pt`](https://github.com/ultralytics/assets/releases): has a
  "sports ball" class, about 6 MB, plus the `ultralytics` package and PyTorch (hundreds of MB).
  **Licence: AGPL-3.0.** Fine for personal use; decide before any public release.
  Save to `models/yolo11n.pt`.
- Roboflow Universe, listed as CC BY 4.0 in search results (pages not readable here):
  [basketball-detection](https://universe.roboflow.com/computer-vision-d5fjh/basketball-detection-dn6fg),
  [basketball-general](https://universe.roboflow.com/shotanalyzer-workspsace/basketball-general).
  Check licence and image sources, then use in Colab.
