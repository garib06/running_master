# Supplied asset audit

All 13 PNGs were inspected in contact sheets. Filenames below refer to the original files under assets. The extraction manifest in tools/assets/source_regions.json records pixel rectangles for every used frame.

| Source | Pixels and format | Visual inventory and treatment |
| --- | --- | --- |
| characters/Blue Runner Animation Sprite Sheet-1 | 1374×1145 RGBA | Six poses across five rows. Rear run, standing, side attack, fall and celebration. Alternate to sheet 7. |
| characters/Blue Runner Animation Sprite Sheet-7 | 1374×1145 RGBA | Six poses across five rows. Rear run, standing, side attack, fall and celebration. Selected for the player. Irregular fall boundaries are configured separately. |
| characters/Colorful 3D Runner Character Sheet-6 | 1374×1145 RGBA | Five columns and three rows. Fifteen rear-facing skin poses extracted for preview. No matching run cycles. |
| characters/Crowd Runner Asset Sprite Sheet Collection-4 | 1374×1145 RGBA | Eight composite panels with small runner and enemy poses, guardians, skins and props. Partly opaque presentation mat makes isolated alpha sheets preferable. |
| characters/Running Master Asset Showcase-3 | 1536×1024 RGB | Packed UI and gameplay mockups, characters, effects and stages on presentation mats. Used as reference only. |
| characters/Running Master Game Asset Sheet-2 | 1536×1024 RGB | Mockup strips, small characters and skins, effects and UI on dark mats. Used as reference only. |
| characters/Vibrant 3D Game Asset Sprite Atlas-5 | 1374×1145 RGBA | Small blue and red poses, boss strips, skins, track modules, UI and props. Alpha ranges from 1 to 252, with residual plate pixels. |
| characters/Vibrant Low-Poly Runner Game Assets-8 | 1374×1145 RGBA | Similar mixed atlas. Alpha never reaches zero. Retained as source. |
| background/ChatGPT Image Dec 5, 2026, 08_34_31 PM-1 | 1448×1086 RGB | Four columns by two rows. City, snow, desert, tropical, sky, royal, neon and lava. Interior crops remove separators. Each contains a painted road. |
| background/ChatGPT Image Dec 5, 2026, 08_34_32 PM-2 | 1448×1086 RGBA | Mixed transparency sheet. Front/side red running and falling, armored guardian, skins, marked gates, obstacles, currencies and effects. Extracted selected poses, posts, spike platform, pickups and effects. |
| background/Running Master World Asset Sheet | 2172×724 RGB | Five main scenery panels, sky strips and trackside props in a presentation layout. Alternate to the portrait composite. |
| castel/ChatGPT Image Dec 5, 2026, 08_33_36 PM-1 | 1448×1086 RGBA | Irregular static building and prop rows. Large castles, walls, bridges, flags, doors and foliage. Extracted isolated blue flag. |
| castel/ChatGPT Image Dec 5, 2026, 08_33_38 PM-2 | 1448×1086 RGBA | Four rows with six frames each. Wooden doors, portcullis, red flag raising and golden celebration. Extracted all four rows. |

RGBA inputs used in the atlas have real transparent pixels. Extraction uses reviewed crop boxes and alpha bounds with edge padding. Each sequence uses one fit scale and a common ground anchor. It keeps source RGB and soft edge alpha.
