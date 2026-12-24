import QtQuick
import QtQuick.Effects

Item {
    id: root

    property url source: ""
    property real blur: 0
    // How much of that blur shows, from 0 to 1, for fading it in and out. The
    // blur's copies stay as they are whatever this is.
    property real blurStrength: 1
    property real pixelRatio: 1
    // An opaque base also hides desktop windows while loading, for images
    // with transparency, and when the wallpaper is missing or unreadable.
    property color color: "#101315"
    readonly property bool sharpReady: wallpaper.status === Image.Ready
    readonly property bool blurReady: root.tilesReady === mirrors.count && mirrors.count > 0
    // Only decode the full-resolution sharp wallpaper once unblurred mode has
    // been requested, keeping it loaded afterward so toggling blur off in
    // Settings stays instant without stalling blurred openings or wasting RAM.
    property bool sharpRequested: root.blur <= 0
    // Keep the blurred backdrop visible across the first blur->0 transition
    // until the sharp decode completes, so the solid base colour never flashes.
    property bool keepBlurTiles: root.blur > 0
    property real heldBlur: root.blur
    readonly property bool showingBlur: root.blur > 0 || root.keepBlurTiles
    // Ready once everything currently drawn is loaded: the sharp wallpaper when
    // unblurred (or the held blur while sharp finishes decoding), or every
    // mirrored copy the blur is drawn from when blurred.
    readonly property bool ready: root.blur <= 0
        ? (root.sharpReady || (root.keepBlurTiles && root.blurReady))
        : root.blurReady
    onBlurChanged: {
        if (root.blur <= 0) {
            root.sharpRequested = true;
            if (root.sharpReady || !root.loadSource)
                root.keepBlurTiles = false;
        } else {
            root.heldBlur = root.blur;
            root.keepBlurTiles = true;
        }
    }
    onLoadSourceChanged: {
        if (root.blur <= 0 && !root.loadSource)
            root.keepBlurTiles = false;
    }
    property int tilesReady: 0
    function countTiles() {
        var ready = 0;
        for (var index = 0; index < mirrors.count; index++) {
            var tile = mirrors.itemAt(index) as Image;
            if (tile && tile.status === Image.Ready)
                ready++;
        }
        root.tilesReady = ready;
    }
    clip: true
    readonly property bool softwareRenderer: GraphicsInfo.api === GraphicsInfo.Software
    // Sharp mode draws baseFill and wallpaper as separate nodes; flatten them
    // into one layer only while fading opacity so baseFill never double-blends
    // through an opaque wallpaper. Blurred mode bakes baseFill into `padded`
    // and hides the outer baseFill, so MultiEffect is already a single node
    // (on Qt's software renderer MultiEffect draws nothing, so baseFill stays).
    layer.enabled: wallpaper.visible && root.sharpReady && root.opacity > 0 && root.opacity < 1

    // Loaded only once laid out: an empty sourceSize would decode the
    // wallpaper at full resolution first, and opening would wait on that.
    // At a fixed size the decoded image is also cached across openings, and
    // every copy below shares it.
    readonly property url loadSource: root.width > 0 && root.height > 0 ? root.source : ""
    readonly property size decodeSize: Qt.size(Math.ceil(root.width * root.pixelRatio), Math.ceil(root.height * root.pixelRatio))
    // The blur is drawn from copies half as large each way: it hides the
    // difference, and every opening uploads them to the GPU anew, which at a
    // large display's full size held up the first frames of the opening.
    readonly property size blurDecodeSize: Qt.size(Math.ceil(root.decodeSize.width / 2), Math.ceil(root.decodeSize.height / 2))
    // On desktop displays, run the MultiEffect blur FBO at half logical size so
    // it matches blurDecodeSize 1:1 and shades 4x fewer pixels per frame. Small
    // views stay at 1:1 so sub-pixel crop edges remain exact.
    readonly property real blurScale: root.decodeSize.width > 1280 ? 0.5 : 1
    // With blur, the blur samples a blur radius past every edge. Mirrored
    // copies of the wallpaper fill that margin, so the edges blur into
    // wallpaper rather than the base colour, while the wallpaper itself keeps
    // the desktop's crop and scale. The clip hides the margin.
    readonly property real bleed: root.showingBlur ? effect.blurMax : 0
    readonly property real blurTileWidth: root.width * root.blurScale
    readonly property real blurTileHeight: root.height * root.blurScale

    Rectangle {
        id: baseFill
        anchors.fill: parent
        color: root.color
        visible: !effect.visible || root.softwareRenderer
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: root.sharpRequested ? root.loadSource : ""
        sourceSize: root.decodeSize
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: root.blur <= 0 && (root.sharpReady || !root.keepBlurTiles)
        onStatusChanged: {
            if ((status === Image.Ready || status === Image.Error) && root.blur <= 0)
                root.keepBlurTiles = false;
        }
    }

    // Keeps the blur's smaller image decoded while sharp mode is shown, so
    // turning blur on in Settings does not wait on a decode.
    Image {
        source: root.blur <= 0 ? root.loadSource : ""
        sourceSize: root.blurDecodeSize
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: false
    }

    Item {
        id: padded
        width: root.blurTileWidth + 2 * root.bleed
        height: root.blurTileHeight + 2 * root.bleed
        visible: false

        Rectangle {
            anchors.fill: parent
            color: root.color
        }

        // The wallpaper in the middle, and a copy mirrored across each edge
        // and corner.
        Repeater {
            id: mirrors
            model: root.showingBlur ? 9 : 0
            onItemAdded: root.countTiles()
            onItemRemoved: root.countTiles()

            Image {
                required property int index
                readonly property int column: index % 3 - 1
                readonly property int row: Math.floor(index / 3) - 1
                x: root.bleed + column * root.blurTileWidth
                y: root.bleed + row * root.blurTileHeight
                width: root.blurTileWidth
                height: root.blurTileHeight
                source: root.loadSource
                sourceSize: root.blurDecodeSize
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                clip: true
                onStatusChanged: root.countTiles()
                transform: Scale {
                    origin.x: root.blurTileWidth / 2
                    origin.y: root.blurTileHeight / 2
                    xScale: column === 0 ? 1 : -1
                    yScale: row === 0 ? 1 : -1
                }
            }
        }
    }

    MultiEffect {
        id: effect
        x: -root.bleed / root.blurScale
        y: -root.bleed / root.blurScale
        width: padded.width
        height: padded.height
        scale: 1 / root.blurScale
        transformOrigin: Item.TopLeft
        source: padded
        visible: root.showingBlur && root.blurReady && !(root.blur <= 0 && root.sharpReady)
        blurEnabled: true
        // Close to Hyprland's blur of the desktop at the same setting.
        blurMax: Math.max(1, Math.round(64 * root.blurScale))
        blur: Math.max(0, Math.min(1, (root.blur > 0 ? root.blur : root.heldBlur) / 20)) * root.blurStrength
        autoPaddingEnabled: false
    }
}
