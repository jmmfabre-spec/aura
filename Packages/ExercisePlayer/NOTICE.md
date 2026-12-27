# ExercisePlayer

The Swift player of [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises),
version 2.0.1 (commit `af19398`), MIT License, Copyright (c) 2026 Mustafa Cihat Aykaş. The licence is in
[LICENSE](LICENSE).

The only change: each type carries `@available(iOS 18.0, macCatalyst 18.0, *)` so the package builds for
Aura's iOS 17 target. Nothing else in the sources was edited, so a later upstream version can be copied over
the same way.

The animations, bodies and equipment the player shows are not in this repository. They come in the optional
"3D exercises" download (Settings › Your data › Storage), built from the same release's `data` folder. That
download carries both licences inside it:

- talktofit-3d-exercises, MIT, for the clips, rigs, skins, catalogue and generated equipment.
- gym3d, MIT, Copyright (c) 2026 devteamdrew, for the gym machines, benches and cable towers
  (`equipment/gym-*`). Its licence text is also here as [gym3d-LICENSE.txt](gym3d-LICENSE.txt), because it
  has to stay with the files when they ship inside an app.

The TalktoFit name and logo are not covered by the MIT licence and are not used in Aura.
