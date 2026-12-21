/// Pacote de detecção e retificação de folhas de gabarito A4.
///
/// Uso principal:
/// ```dart
/// import 'package:folha_detector/folha_detector.dart';
///
/// final detection = detectSheet(grayImage);
/// if (detection != null) {
///   final aligned = rectifySheet(colorImage, detection);
/// }
/// ```
library;

export 'src/anchor_detector.dart'
    show
        Pt,
        anchorTargets,
        anchorTargetsHd,
        findA4Quad,
        focusScore,
        minimumFocus,
        pageWidth,
        pageHeight,
        pageWidthHd,
        pageHeightHd,
        anchorSize,
        paginaJaAlinhada,
        quadradosNosCantos;

export 'src/sheet_detector.dart'
    show
        SheetDetection,
        detectSheet,
        detectAlignedPage,
        rectifySheet,
        rectifySheetHd,
        refinarPapel,
        scaleDetection,
        focusReference;

export 'src/scanner_service.dart'
    show detectDocumentCandidates, orderPoints;

export 'src/nativo.dart'
    show Caixa, caixaDe, recorte, media, maiorTom, areaGirada, coordenadas, pincel;

export 'src/opencv.dart';
