import QtQuick
import QtTest
import ".."

TestCase {
    id: testCase
    name: "WallpaperBackdrop"
    when: windowShown
    visible: true
    width: 100
    height: 60

    WallpaperBackdrop {
        id: backdrop
        width: 100
        height: 60
        color: "#102030"
    }

    function svg(contents, width, height) {
        return "data:image/svg+xml," + encodeURIComponent(
            '<svg xmlns="http://www.w3.org/2000/svg" width="' + width
            + '" height="' + height + '">' + contents + '</svg>');
    }

    function init() {
        backdrop.blur = 0;
        backdrop.blurStrength = 1;
        backdrop.opacity = 1;
        backdrop.source = "";
    }

    function test_missingWallpaperIsOpaque() {
        verify(!backdrop.ready);
        var image = grabImage(backdrop);
        compare(image.pixel(50, 30), Qt.color("#102030"));
        compare(image.alpha(50, 30), 255);
    }

    function test_transparentWallpaperKeepsOpaqueBase() {
        backdrop.source = svg('<rect width="50" height="60" fill="red"/>', 100, 60);
        tryCompare(backdrop, "ready", true);
        var image = grabImage(backdrop);
        compare(image.pixel(25, 30), Qt.color("red"));
        compare(image.pixel(75, 30), Qt.color("#102030"));
        compare(image.alpha(75, 30), 255);
    }

    function test_wallpaperCropsInsteadOfStretching() {
        backdrop.source = svg('<rect width="300" height="60" fill="blue"/>'
            + '<rect x="100" width="100" height="60" fill="red"/>', 300, 60);
        tryCompare(backdrop, "ready", true);
        var image = grabImage(backdrop);
        compare(image.pixel(10, 30), Qt.color("red"));
        compare(image.pixel(90, 30), Qt.color("red"));
    }

    function test_blurCanBeEnabledAndRemoved() {
        backdrop.source = svg('<rect width="100" height="60" fill="white"/>'
            + '<rect width="50" height="60" fill="black"/>', 100, 60);
        tryCompare(backdrop, "ready", true);
        var sharp = grabImage(backdrop);
        backdrop.blur = 20;
        tryCompare(backdrop, "ready", true);
        if (multiEffectSupported()) {
            var blurred = grabImage(backdrop);
            var scale = blurred.width / backdrop.width;
            verify(blurred.red(Math.round(45 * scale), Math.round(30 * scale)) > sharp.red(Math.round(45 * scale), Math.round(30 * scale)),
                "blur softens the black/white boundary");
            compare(blurred.alpha(Math.round(50 * scale), Math.round(30 * scale)), 255);
        }
        backdrop.blur = 0;
        verify(grabImage(backdrop).equals(sharp), "turning blur off restores the wallpaper");
    }

    function test_blurredBackdropIsReadyOnlyWithEveryCopyLoaded() {
        backdrop.source = svg('<rect width="100" height="60" fill="white"/>', 100, 60);
        tryCompare(backdrop, "ready", true);
        backdrop.blur = 4;
        tryCompare(backdrop, "ready", true);
        compare(backdrop.tilesReady, 9, "the blur waits for every mirrored copy");
        backdrop.blur = 0;
        verify(backdrop.ready, "without blur only the wallpaper itself counts");
    }

    function test_turningBlurOffStaysReadyWhileSharpDecodes() {
        var dynamicBackdrop = createTemporaryObject(dynamicBackdropComponent, testCase, {
            width: 100,
            height: 60,
            color: "#102030",
            blur: 12,
            source: svg('<rect width="100" height="60" fill="red"/>', 100, 60)
        });
        verify(dynamicBackdrop !== null);
        tryCompare(dynamicBackdrop, "ready", true);
        verify(!dynamicBackdrop.sharpRequested, "blurred startup skips full-size sharp decode");
        dynamicBackdrop.blur = 0;
        verify(dynamicBackdrop.ready, "ready does not drop while sharp wallpaper decodes");
        tryCompare(dynamicBackdrop, "sharpReady", true);
        verify(dynamicBackdrop.ready, "remains ready after sharp wallpaper finishes");
        var image = grabImage(dynamicBackdrop);
        compare(image.pixel(50, 30), Qt.color("red"));
    }

    Component {
        id: dynamicBackdropComponent
        WallpaperBackdrop {}
    }

    Component {
        id: fadeHostComponent
        Rectangle {
            width: 100
            height: 60
            color: "#ffffff"
            property alias backdrop: innerBackdrop

            WallpaperBackdrop {
                id: innerBackdrop
                anchors.fill: parent
                color: "#102030"
            }
        }
    }

    function test_fadingSharpWallpaperDoesNotDoubleBlendBaseColor() {
        var host = createTemporaryObject(fadeHostComponent, testCase, {});
        verify(host !== null);
        host.backdrop.source = svg('<rect width="50" height="60" fill="white"/>', 100, 60);
        tryCompare(host.backdrop, "ready", true);
        host.backdrop.opacity = 0.5;
        waitForRendering(host);
        var image = grabImage(host);
        var scale = image.width / host.width;
        // Opaque white over white at 50% opacity must stay white (no dark base bleed).
        verify(image.red(Math.round(25 * scale), Math.round(30 * scale)) >= 252,
            "opaque wallpaper pixel does not darken from base fill double-blend");
        // Transparent half still blends the dark base (#102030) at 50% over white (~136).
        var transparentRed = image.red(Math.round(75 * scale), Math.round(30 * scale));
        verify(transparentRed > 115 && transparentRed < 155,
            "transparent wallpaper pixel still fades with the base color (got red=" + transparentRed + ")");
    }

    function test_fadingBlurredWallpaperDoesNotDoubleBlendBaseColor() {
        if (!multiEffectSupported())
            skip("blur is not rendered on this platform");
        var host = createTemporaryObject(fadeHostComponent, testCase, {});
        verify(host !== null);
        host.backdrop.blur = 4;
        host.backdrop.blurStrength = 0;
        host.backdrop.source = svg('<rect width="50" height="60" fill="white"/>', 100, 60);
        tryCompare(host.backdrop, "ready", true);
        host.backdrop.opacity = 0.5;
        waitForRendering(host);
        var image = grabImage(host);
        var scale = image.width / host.width;
        verify(image.red(Math.round(25 * scale), Math.round(30 * scale)) >= 252,
            "blurred wallpaper at blurStrength 0 does not darken from base fill double-blend");
        var transparentRed = image.red(Math.round(75 * scale), Math.round(30 * scale));
        verify(transparentRed > 115 && transparentRed < 155,
            "transparent blurred wallpaper still fades with the base color (got red=" + transparentRed + ")");
    }

    // The offscreen test platform uses Qt's software renderer, which draws no
    // MultiEffect blur, so these checks run only on a GPU-backed renderer.
    function multiEffectSupported() {
        return testCase.GraphicsInfo.api !== GraphicsInfo.Software
            && testCase.GraphicsInfo.api !== GraphicsInfo.Null;
    }

    function grabBlurred() {
        if (!multiEffectSupported())
            skip("blur is not rendered on this platform");
        tryCompare(backdrop, "ready", true);
        waitForRendering(backdrop);
        return grabImage(backdrop);
    }

    function test_blurKeepsTheDesktopCropAndScale() {
        // The desktop shows this wallpaper unscaled, with its edge at x = 25.
        backdrop.source = svg('<rect width="100" height="60" fill="white"/>'
            + '<rect width="25" height="60" fill="black"/>', 100, 60);
        tryCompare(backdrop, "ready", true);
        backdrop.blur = 4;
        var blurred = grabBlurred();
        // A grab is in device pixels, which a scaled display has more of.
        var scale = blurred.width / backdrop.width;
        function redAt(x) { return blurred.red(Math.round(x * scale), Math.round(30 * scale)); }
        verify(redAt(4) < 60, "the black part stays at the left edge");
        verify(redAt(25) > 70 && redAt(25) < 185, "the edge stays at x = 25");
        verify(redAt(60) > 220, "the white part keeps its place");
    }

    function test_blurredEdgesStayWallpaper() {
        backdrop.source = svg('<rect width="100" height="60" fill="white"/>', 100, 60);
        tryCompare(backdrop, "ready", true);
        backdrop.blur = 20;
        var blurred = grabBlurred();
        verify(blurred.red(0, 0) > 245, "a corner does not blur into the base colour");
        verify(blurred.red(50, 59) > 245, "an edge does not blur into the base colour");
    }
}
