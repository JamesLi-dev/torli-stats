# Third-party notices

## Blip measurement engine

Torli Stats includes a modified subset of [Blip](https://github.com/picogeeks/blip)
by Soumitri Pattnaik, Copyright (c) 2026, under the [MIT license](tools/blip-lite/LICENSE).
The bundled helper uses native TLS, a fixed list of destinations, capped transfers and a
versioned event protocol. The app includes the upstream notice in
`Licenses/Blip-MIT.txt` and the selected MIT and Unicode notices for its locked
Rust dependencies in `Licenses/Blip-dependencies.txt` under Contents/Resources.

## RunCatNeo runner artwork

`Resources/runner-*.png` contains the running animations used by the Torli
Stats status-bar logo: RunCat, Beagle, Chicken, Dinosaur, Fishman, Frog, Horse,
Rabbit, Rubber Duck, Classic Cat, Golden Retriever, Cat's Tail, Chinese Dragon,
Dots, Record Player, Wall Breaker, Dojo Panda, Flash Cat, Fried Shrimp on the
Loose, and Golden Cat.

- Artwork copyright: Copyright 2026 Kyome22 (Takuto Nakamura), IshankChoudhary,
  and 总钻风 (custsly)
- Source projects: [RunCatNeo](https://github.com/runcat-dev/RunCatNeo) and
  [RunnerGallery](https://github.com/runcat-dev/RunnerGallery)
- License: Apache License, Version 2.0
- License text: [`LICENSES/Apache-2.0.txt`](LICENSES/Apache-2.0.txt)
- RunnerGallery metadata attribution:
  - Classic Cat, Golden Retriever, Cat's Tail, Dots, Record Player, Flash Cat,
    and Golden Cat: Takuto Nakamura (Kyome22)
  - Chinese Dragon: Lens Monk (FrankIndie)
  - Fried Shrimp on the Loose: kuwabaky.com
  - Wall Breaker: 总钻风 (custsly)
  - Dojo Panda: IshankChoudhary

The frames for Cat's Tail, Chinese Dragon, Dots, Record Player, Flash Cat,
Fried Shrimp on the Loose, and Golden Cat were packed in numerical order
into horizontal sprite sheets from [RunnerGallery at 3cb9ac4](https://github.com/runcat-dev/RunnerGallery/tree/3cb9ac417f4a89d4e26aac95b39b02074fd44441/runners).
The original pixel data is unchanged. Monochrome animations use the menu bar's
foreground color. Color animations retain their original colors.

## Notes and edge-deck implementation

Torli Stats embeds and adapts an MIT-licensed notes, edge-deck, editing,
archive, import/export, keyboard-shortcut, and localization implementation.

- Copyright: Copyright 2026 Aymen Hamza
- License: MIT License
- License text: [`LICENSES/Notes-Engine-MIT.txt`](LICENSES/Notes-Engine-MIT.txt)

## Zstandard decompressor

The app includes the Zstandard 1.5.7 streaming decompressor from
https://github.com/facebook/zstd/tree/v1.5.7 under its BSD license.
Copyright (c) Meta Platforms, Inc. and affiliates. All rights reserved.

The source in `Sources/CZstd/zstddeclib.c` was generated from the upstream
`build/single_file_libs/zstddeclib-in.c` with `combine.py -r ../../lib -x legacy/zstd_legacy.h -o zstddeclib.c zstddeclib-in.c`.
The public headers are copied from upstream `lib/zstd.h` and `lib/zstd_errors.h`.
The license is included in `LICENSES/Zstandard-BSD.txt`.
