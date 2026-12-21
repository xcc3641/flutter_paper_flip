/// Soft, curling paper page turns in single-page or two-page layouts,
/// rendered in 3D with flutter_scene.
library;

export 'package:flutter_scene/scene.dart'
    show AntiAliasingMode, DirectionalShadowFilter;

export 'src/book_camera.dart' show BookCamera;
export 'src/page_textures.dart' show PaperBookLiveOnly;
export 'src/paper_book.dart'
    show PaperBook, PaperBookPageChanged, PaperBookStyle;
export 'src/paper_book_controller.dart'
    show
        PaperBookController,
        PaperBookLayout,
        SheetPose,
        SheetState,
        sheetPose,
        releaseCurve,
        damp;
export 'src/paper_curl.dart'
    show
        CurlParams,
        PaperGrid,
        paperPoint,
        spineLift,
        kPageAspect,
        kHalfPageHeight;
