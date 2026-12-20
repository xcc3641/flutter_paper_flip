## 0.1.0

* First replica of the soft desktop page curl: CPU-deformed sheets in
  flutter_scene, drag / tap / hold-to-repeat turns, velocity-aware release,
  PBR lighting and a shadow-casting key light.
* `PaperBookLayout.single`: one page bound at the left spine for phones,
  next to the two-page `spread` for tablets.
* Lower GPU memory and frame cost: render target at texture density,
  shared blank backs in single layout, 1024² shadow map, buried sheets
  skipped, precomputed curl terms. `PaperBookStyle.renderScale` and
  `antiAliasing`.
