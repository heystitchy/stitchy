// SPDX-License-Identifier: GPL-3.0-or-later
// Renders Stitchy's app icon.
// Run: swift -O Scripts/make-icon.swift [preview-dir]
//
// A soft white character on a dark charcoal tile with a navy rim, one arm up
// over its brow like it is shading its eyes and looking into the distance,
// one eye shut, one eye open, a little ear on its right. The outlines were
// traced from the drawn logo (a 1376x768 artboard) and are placed on the tile
// with one transform.
//
// The same shapes are drawn with Core Graphics for the PNGs and the .icns, and
// written as an animated SVG: the character leans to look left, gathers itself
// and hops, lands with a squash, leans to look right and settles, its face
// turning with it; the open eye blinks and the ear flicks on landing.
//
// Writes Stitchy/Resources/AppIcon.icns, docs/icon.png and docs/logo/*. With a
// directory argument it writes only preview files there.
import AppKit

let args = CommandLine.arguments
let root = URL(fileURLWithPath: args[0]).deletingLastPathComponent().deletingLastPathComponent()

// MARK: Look

let tileTop: UInt32 = 0x303437, tileBottom: UInt32 = 0x1E1F21
let rim: UInt32 = 0x33465F, navy: UInt32 = 0x182B50
let inkSpread: CGFloat = 3
/// Artboard to canvas: the artboard's tile (x 355...1020, y 52...715) onto the 824 px icon tile.
let art = CGAffineTransform(translationX: 100 - 355 * 1.239, y: 100 - 52 * 1.239).scaledBy(x: 1.239, y: 1.239)

// MARK: Shapes (artboard coordinates, y down; traced, all filled)

let body = "M499.9 494.1C496.3 485.0 498.4 488.8 496.0 484.0C493.6 479.2 492.9 475.6 485.6 465.4C478.4 455.1 459.9 432.8 452.4 422.6C444.8 412.5 444.1 410.9 440.4 404.6C436.6 398.4 432.5 391.5 429.7 385.3C426.8 379.2 425.0 372.9 423.4 367.6C421.8 362.4 420.9 357.5 420.1 353.9C419.4 350.2 419.2 351.3 419.0 346.0C418.9 340.7 418.4 329.5 419.0 322.0C419.7 314.6 421.8 306.6 423.1 301.1C424.5 295.7 425.3 293.8 427.4 289.4C429.4 284.9 432.0 279.5 435.4 274.4C438.7 269.2 443.4 262.9 447.3 258.3C451.2 253.7 454.4 250.6 458.8 246.8C463.1 243.0 466.3 240.2 473.4 235.4C480.4 230.6 492.7 222.7 501.0 218.0C509.3 213.3 515.8 210.6 523.4 207.4C530.9 204.1 538.9 201.0 546.4 198.4C553.9 195.7 558.1 194.1 568.4 191.4C578.7 188.7 595.9 184.4 608.1 182.1C620.4 179.9 630.4 178.8 642.0 178.0C653.6 177.3 672.1 178.2 677.8 177.9C683.5 177.5 676.5 176.5 676.3 176.0C676.2 175.5 675.0 175.6 676.8 174.8C678.7 174.1 684.9 172.8 687.5 171.5C690.0 170.2 688.1 168.1 692.1 167.1C696.2 166.2 705.7 166.0 712.0 166.0C718.3 166.0 722.5 166.2 730.0 167.0C737.4 167.9 749.7 169.8 756.9 171.1C764.0 172.5 767.6 173.6 772.9 175.1C778.1 176.7 782.4 178.0 788.3 180.7C794.3 183.4 802.2 187.3 808.6 191.4C815.1 195.4 821.6 200.1 827.2 204.8C832.8 209.5 836.5 213.0 842.2 219.8C848.0 226.5 856.4 237.8 861.6 245.4C866.9 253.0 867.2 253.0 873.6 265.4C880.1 277.7 895.7 310.9 900.4 319.3C905.0 327.6 900.9 316.3 901.5 315.5C902.2 314.7 903.3 314.3 904.2 314.5C905.1 314.7 905.7 316.4 907.1 316.8C908.5 317.1 911.2 316.3 912.6 316.6C914.1 317.0 915.3 318.2 915.6 319.0C915.9 319.8 913.2 318.3 914.4 321.7C915.6 325.1 920.3 333.4 922.6 339.4C925.0 345.3 926.6 349.4 928.6 357.4C930.7 365.3 933.5 379.4 934.9 387.1C936.2 394.9 936.7 396.3 937.0 404.0C937.2 411.8 937.2 428.3 936.5 433.7C935.7 439.2 933.8 436.2 932.6 436.6C931.5 437.1 930.5 437.2 929.5 436.5C928.5 435.8 927.1 434.3 926.7 432.6C926.2 431.0 926.9 427.4 926.6 426.7C926.4 425.9 925.8 423.4 925.1 428.1C924.5 432.9 924.2 444.7 923.0 455.0C921.7 465.2 919.6 479.9 917.9 489.9C916.1 499.8 915.2 505.7 912.6 514.6C910.1 523.6 905.1 537.3 902.6 543.6C900.1 549.9 899.9 549.2 897.6 552.6C895.4 556.1 892.8 560.3 889.2 564.2C885.7 568.2 880.7 573.0 876.2 576.2C871.8 579.4 866.8 581.8 862.6 583.6C858.4 585.4 855.9 586.4 851.0 587.0C846.0 587.5 837.0 587.1 833.0 587.0C829.1 586.8 830.4 586.8 827.1 585.9C823.9 584.9 819.7 584.1 813.7 581.3C807.6 578.6 794.8 571.5 790.8 569.2C786.7 566.9 789.5 568.2 789.4 567.6C789.3 567.1 788.2 567.1 790.2 566.1C792.1 565.2 796.3 564.3 801.0 562.0C805.7 559.7 814.9 554.6 818.2 552.2C821.5 549.8 820.2 548.8 820.6 547.6C821.0 546.5 820.9 546.1 820.6 545.4C820.3 544.7 819.6 543.9 818.6 543.4C817.7 542.8 821.8 539.4 815.0 542.1C808.2 544.8 789.8 554.8 777.6 559.6C765.4 564.4 757.0 567.2 741.9 570.9C726.7 574.6 702.1 579.5 686.9 581.9C671.6 584.2 659.5 582.7 650.1 585.1C640.8 587.6 635.5 594.0 630.6 596.6C625.7 599.2 623.9 599.6 620.6 600.6C617.3 601.7 615.8 602.5 610.9 602.9C605.9 603.2 595.5 603.1 591.0 603.0C586.6 602.8 588.0 603.0 584.1 601.9C580.3 600.7 572.8 598.7 567.7 596.3C562.5 594.0 558.7 592.2 553.4 587.6C548.0 583.1 540.1 574.4 535.8 569.2C531.4 564.1 530.4 561.7 527.4 556.6C524.3 551.5 522.0 549.0 517.4 538.6C512.8 528.2 503.5 503.2 499.9 494.1Z"
let ear = "M918.7 331.3C916.6 326.6 914.9 323.5 914.4 321.7C913.9 319.9 913.1 319.3 915.7 320.4C918.2 321.5 924.8 325.1 929.6 328.4C934.5 331.7 941.0 337.0 944.7 340.3C948.5 343.5 949.9 345.1 952.2 347.8C954.5 350.5 956.7 353.3 958.6 356.4C960.5 359.5 962.4 363.4 963.6 366.4C964.8 369.3 965.3 370.0 965.9 374.1C966.4 378.2 967.4 385.8 967.0 391.0C966.5 396.2 964.4 402.0 963.3 405.3C962.3 408.6 962.4 408.1 960.6 410.6C958.9 413.2 955.3 417.8 952.7 420.7C950.2 423.7 947.7 426.2 945.2 428.2C942.7 430.2 939.2 432.1 937.7 432.6C936.1 433.1 936.2 431.9 936.1 431.0C936.0 430.1 936.8 431.5 937.0 427.0C937.1 422.5 937.6 412.5 937.0 404.0C936.3 395.6 934.6 385.1 932.9 376.1C931.1 367.2 929.0 357.8 926.6 350.4C924.3 342.9 920.7 336.1 918.7 331.3Z"
let arm = "M551.0 375.0C550.2 375.4 549.7 375.8 549.0 375.8C548.3 375.8 548.0 375.8 547.0 375.0C546.0 374.2 544.8 374.1 543.0 371.0C541.2 367.9 538.0 361.8 536.3 356.7C534.7 351.5 533.6 344.1 533.0 340.0C532.5 335.9 532.8 334.5 533.0 332.0C533.2 329.5 533.2 328.7 534.1 325.1C535.0 321.5 537.0 314.1 538.3 310.3C539.7 306.5 540.6 305.3 542.3 302.3C544.1 299.4 545.4 296.7 548.8 292.8C552.2 288.8 559.7 281.6 562.8 278.8C565.8 275.9 566.3 276.0 567.2 275.5C568.2 274.9 568.3 275.7 568.5 275.5C568.8 275.3 568.1 274.9 568.6 274.3C569.0 273.8 569.5 273.5 571.3 272.3C573.1 271.2 574.7 269.8 579.3 267.3C584.0 264.8 591.2 260.7 599.3 257.3C607.5 254.0 614.2 250.9 628.1 247.1C642.0 243.3 670.9 237.7 682.7 234.7C694.4 231.6 694.5 230.5 698.7 228.7C702.8 226.8 705.6 224.9 707.7 223.7C709.8 222.4 709.3 223.0 711.2 221.2C713.2 219.5 717.5 215.3 719.2 213.2C721.0 211.1 721.0 210.5 721.7 208.7C722.3 206.8 723.1 204.4 723.0 202.0C722.8 199.6 721.9 196.5 720.7 194.3C719.4 192.2 718.3 191.2 715.7 189.3C713.0 187.5 708.1 184.9 704.7 183.3C701.2 181.8 699.1 181.1 694.9 180.1C690.7 179.1 682.3 178.1 679.2 177.5C676.2 177.0 677.0 176.9 676.5 176.5C676.0 176.2 676.1 175.8 676.4 175.3C676.6 174.9 677.4 174.4 678.1 174.1C678.9 173.9 680.0 174.2 680.9 173.9C681.7 173.5 682.1 172.5 683.1 172.1C684.1 171.8 685.8 172.4 686.9 171.9C688.0 171.3 688.9 169.4 689.8 168.8C690.6 168.1 688.7 167.4 692.0 168.0C695.3 168.6 705.3 171.0 709.7 172.3C714.0 173.7 715.9 174.9 718.0 176.0C720.1 177.1 720.4 177.1 722.2 178.8C724.1 180.4 727.3 183.3 729.2 185.8C731.1 188.2 732.7 191.1 733.7 193.3C734.6 195.6 734.8 196.7 735.0 199.0C735.2 201.3 735.4 204.4 735.0 207.0C734.6 209.6 733.7 212.2 732.7 214.7C731.6 217.1 731.1 218.9 728.7 221.7C726.3 224.4 722.7 228.1 718.2 231.2C713.7 234.4 706.8 238.3 701.7 240.7C696.6 243.1 692.6 244.1 687.7 245.7C682.7 247.2 677.5 248.6 671.9 249.9C666.3 251.1 660.6 251.7 654.1 253.1C647.6 254.5 638.9 256.6 633.1 258.1C627.3 259.6 624.6 260.5 619.3 262.3C614.0 264.2 606.7 267.0 601.3 269.3C596.0 271.7 591.2 274.2 587.3 276.3C583.5 278.5 581.3 280.3 578.3 282.3C575.4 284.4 572.9 286.0 569.8 288.8C566.7 291.5 562.2 296.2 559.8 298.8C557.4 301.4 557.1 301.6 555.3 304.3C553.6 307.1 550.9 311.4 549.3 315.3C547.8 319.3 546.7 323.7 546.1 328.1C545.6 332.5 545.8 338.7 546.0 342.0C546.2 345.3 546.6 345.6 547.1 347.9C547.7 350.2 548.0 352.5 549.3 355.7C550.6 358.9 554.0 364.5 554.9 367.1C555.8 369.7 554.9 370.7 554.6 371.4C554.4 372.1 553.7 371.1 553.5 371.5C553.3 371.8 553.9 373.0 553.5 373.6C553.1 374.2 551.8 374.6 551.0 375.0Z"
let eye = "M803.0 241.0C804.8 241.0 807.1 240.9 808.9 241.1C810.7 241.3 811.9 241.6 813.7 242.3C815.4 243.1 818.2 244.9 819.2 245.8C820.2 246.6 819.1 247.2 819.5 247.5C819.8 247.9 820.4 247.2 821.2 247.8C822.1 248.4 823.2 249.0 824.8 251.2C826.3 253.5 829.1 257.9 830.7 261.3C832.2 264.8 833.3 267.5 833.9 272.1C834.4 276.7 834.4 284.9 834.0 289.0C833.6 293.1 832.5 294.6 831.7 296.7C830.9 298.7 830.3 299.8 829.2 301.2C828.2 302.7 826.7 304.2 825.2 305.2C823.8 306.3 822.2 307.0 820.7 307.7C819.1 308.3 817.8 308.9 815.9 308.9C814.0 308.9 811.5 308.6 809.1 307.9C806.7 307.2 803.9 306.4 801.3 304.7C798.8 302.9 796.1 300.4 793.8 297.2C791.4 294.1 789.1 289.9 787.3 285.7C785.6 281.4 784.0 276.2 783.1 271.9C782.2 267.6 782.0 263.3 782.0 260.0C782.0 256.7 782.6 254.2 783.1 252.1C783.7 250.0 784.5 248.6 785.3 247.3C786.2 246.0 787.2 245.2 788.3 244.3C789.5 243.5 790.7 242.9 792.3 242.3C794.0 241.8 796.3 241.3 798.1 241.1C799.9 240.9 801.2 241.0 803.0 241.0Z"
let wink = "M657.7 303.7C663.1 301.4 672.8 298.9 675.9 297.9C679.0 296.9 676.4 297.8 676.4 297.7C676.4 297.5 677.2 297.6 676.0 297.0C674.7 296.4 672.6 295.1 668.9 294.1C665.2 293.1 657.5 291.6 653.9 291.1C650.2 290.6 648.8 291.2 647.0 291.0C645.2 290.8 646.1 290.2 643.0 290.0C639.8 289.8 631.0 290.2 628.1 289.9C625.2 289.6 626.3 288.9 625.8 288.2C625.3 287.6 625.0 286.7 625.0 286.0C625.0 285.3 625.1 284.6 625.8 283.8C626.4 282.9 627.5 281.7 628.8 280.8C630.0 279.9 630.5 279.3 633.4 278.4C636.2 277.4 642.8 275.7 646.1 275.1C649.4 274.5 651.2 275.2 653.0 275.0C654.8 274.8 655.4 274.2 657.0 274.0C658.7 273.9 659.6 273.8 662.9 274.1C666.2 274.5 671.1 274.7 676.9 276.1C682.7 277.5 692.1 280.4 697.7 282.3C703.2 284.3 706.9 286.4 710.0 288.0C713.1 289.6 714.4 290.5 716.2 291.8C718.1 293.1 719.9 294.1 721.2 295.8C722.5 297.5 723.5 300.5 724.0 302.0C724.4 303.5 724.3 303.6 723.9 304.9C723.5 306.2 722.5 308.4 721.7 309.7C720.8 310.9 719.6 312.0 718.6 312.6C717.6 313.3 720.1 313.4 715.7 313.7C711.2 313.9 699.3 313.4 692.0 314.0C684.8 314.6 678.4 315.7 672.1 317.1C665.8 318.5 660.9 319.9 654.3 322.3C647.8 324.8 636.8 330.4 633.0 332.0C629.2 333.5 631.8 331.9 631.6 331.6C631.3 331.4 631.9 330.6 631.5 330.5C631.2 330.3 630.1 331.1 629.6 330.6C629.0 330.2 628.1 329.2 628.1 327.9C628.2 326.6 628.5 324.6 629.8 322.8C631.0 320.9 634.2 318.1 635.8 316.8C637.3 315.4 638.5 314.8 639.2 314.5C640.0 314.1 640.3 314.7 640.5 314.5C640.8 314.3 640.1 313.9 640.6 313.3C641.0 312.8 640.5 313.0 643.3 311.3C646.2 309.7 652.2 305.9 657.7 303.7Z"
let earLine = "M918.7 331.3C920.1 334.3 921.0 334.9 922.7 339.3C924.4 343.8 927.9 354.6 928.9 358.1C929.8 361.6 928.3 359.5 928.5 360.2C928.6 360.9 929.5 361.1 929.9 362.1C930.3 363.1 929.9 360.8 930.9 366.1C931.9 371.4 935.0 388.3 935.9 394.1C936.8 399.9 935.9 399.2 936.1 400.9C936.3 402.5 936.8 399.7 937.0 404.0C937.1 408.4 937.1 422.5 937.0 427.0C936.8 431.5 936.1 429.9 936.0 431.0C936.0 432.1 936.8 433.0 936.5 433.8C936.3 434.5 935.4 435.1 934.7 435.7C933.9 436.2 932.8 436.7 931.9 436.9C931.0 437.0 930.4 437.3 929.5 436.5C928.5 435.8 926.9 433.6 926.5 432.2C926.1 430.8 927.2 431.1 927.0 428.0C926.7 425.0 925.3 418.0 925.0 414.0C924.7 410.0 925.2 407.2 925.0 404.0C924.8 400.9 925.1 401.8 923.9 395.1C922.7 388.5 919.9 372.6 917.9 364.1C915.9 355.6 914.1 350.8 911.7 344.3C909.2 337.9 904.9 329.5 903.3 325.7C901.8 321.8 902.8 322.3 902.4 321.3C902.1 320.4 901.3 320.9 901.1 319.9C901.0 318.9 901.0 316.4 901.5 315.5C902.0 314.6 903.3 314.2 904.2 314.5C905.2 314.7 905.7 316.5 907.1 316.9C908.5 317.2 911.2 316.2 912.7 316.6C914.1 316.9 915.5 318.1 915.8 319.0C916.0 319.9 913.9 319.6 914.4 321.7C914.8 323.7 917.3 328.4 918.7 331.3Z"

/// Absolute M, L, C and Z path data to a CGPath.
func cgPath(_ d: String) -> CGPath {
    let p = CGMutablePath()
    var cmd: Character = "M", nums: [CGFloat] = [], num = "", started = false
    func flushNum() { if !num.isEmpty { nums.append(CGFloat(Double(num)!)); num = "" } }
    func run() {
        switch cmd {
        case "M": p.move(to: CGPoint(x: nums[0], y: nums[1]))
        case "L": for i in stride(from: 0, to: nums.count, by: 2) { p.addLine(to: CGPoint(x: nums[i], y: nums[i + 1])) }
        case "C": for i in stride(from: 0, to: nums.count, by: 6) {
            p.addCurve(to: CGPoint(x: nums[i + 4], y: nums[i + 5]), control1: CGPoint(x: nums[i], y: nums[i + 1]), control2: CGPoint(x: nums[i + 2], y: nums[i + 3]))
        }
        case "Z": p.closeSubpath()
        default: fatalError("unsupported path command \(cmd)")
        }
        nums = []
    }
    for ch in d {
        if ch.isLetter { flushNum(); if started { run() }; cmd = ch; started = true }
        else if ch == " " || ch == "," { flushNum() }
        else if ch == "-" { flushNum(); num = "-" }
        else { num.append(ch) }
    }
    flushNum(); run()
    return p
}


// MARK: Core Graphics

func rgb(_ h: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
func hex(_ h: UInt32) -> String { String(format: "#%06X", h) }

func render(px: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(px) / 1024
    ctx.scaleBy(x: k, y: k); ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 30 * k, color: CGColor(gray: 0, alpha: 0.32))
    ctx.addPath(tile); ctx.setFillColor(rgb(tileBottom)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(tileTop), rgb(tileBottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    ctx.addPath(tile); ctx.setLineWidth(20); ctx.setStrokeColor(rgb(rim)); ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.concatenate(art)
    ctx.setFillColor(.white)
    for d in [ear, body] { ctx.addPath(cgPath(d)); ctx.fillPath() }
    // The trace sits a hair inside the drawn ink; a thin stroke of the same navy restores its weight.
    ctx.setFillColor(rgb(navy)); ctx.setStrokeColor(rgb(navy)); ctx.setLineWidth(inkSpread); ctx.setLineJoin(.round)
    for d in [earLine, arm, wink, eye] { ctx.addPath(cgPath(d)); ctx.drawPath(using: .fillStroke) }
    ctx.restoreGState()
    return ctx.makeImage()!
}

func png(_ img: CGImage) -> Data { NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])! }

// MARK: Animated SVG

func animatedSVG() -> String {
    let m = art, ink = hex(navy)
    return """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="Stitchy">
      <title>Stitchy</title>
      <defs>
        <clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>
        <clipPath id="skin"><path d="\(body)"/></clipPath>
        <linearGradient id="bg" x1="0" y1="100" x2="0" y2="924" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="\(hex(tileTop))"/><stop offset="1" stop-color="\(hex(tileBottom))"/>
        </linearGradient>
        <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">
          <feDropShadow dx="0" dy="12" stdDeviation="15" flood-color="#000000" flood-opacity="0.32"/>
        </filter>
      </defs>
      <style>
        /* One 8 s story: look left, hop, look right, settle. */
        .char { transform-box: fill-box; transform-origin: 50% 100%; animation: char 8s infinite; }
        @keyframes char {
          0% { transform: translate(0, 0) rotate(0deg) scale(1, 1); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          12% { transform: translate(-6px, 0) rotate(-7deg) scale(0.99, 1.01); animation-timing-function: ease-in-out; }
          22% { transform: translate(-7px, 0) rotate(-6deg) scale(1, 1); animation-timing-function: ease-in-out; }
          31% { transform: translate(-6px, 0) rotate(-7deg) scale(0.99, 1.01); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          38% { transform: translate(0, 0) rotate(0deg) scale(1.07, 0.92); animation-timing-function: cubic-bezier(0.2, 0.6, 0.35, 1); }
          44% { transform: translate(0, -46px) rotate(0deg) scale(0.95, 1.07); animation-timing-function: cubic-bezier(0.55, 0, 0.8, 0.4); }
          50% { transform: translate(0, 0) rotate(0deg) scale(1.09, 0.9); animation-timing-function: cubic-bezier(0.2, 0.7, 0.3, 1); }
          55% { transform: translate(0, 0) rotate(0deg) scale(0.98, 1.02); animation-timing-function: ease-out; }
          58% { transform: translate(0, 0) rotate(0deg) scale(1, 1); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          68% { transform: translate(6px, 0) rotate(7deg) scale(0.99, 1.01); animation-timing-function: ease-in-out; }
          78% { transform: translate(7px, 0) rotate(6deg) scale(1, 1); animation-timing-function: ease-in-out; }
          86% { transform: translate(6px, 0) rotate(7deg) scale(0.99, 1.01); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          96%, 100% { transform: translate(0, 0) rotate(0deg) scale(1, 1); }
        }
        /* The face turns with the body, a little further, so the head reads as looking. */
        .face { animation: face 8s infinite; }
        @keyframes face {
          0% { transform: translate(0, 0); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          12%, 31% { transform: translate(-5px, -1px); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          38% { transform: translate(0, 2px); }
          44% { transform: translate(0, -3px); }
          50% { transform: translate(0, 3px); animation-timing-function: ease-out; }
          58% { transform: translate(0, 0); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          68%, 86% { transform: translate(5px, -1px); animation-timing-function: cubic-bezier(0.45, 0, 0.3, 1); }
          96%, 100% { transform: translate(0, 0); }
        }
        .eye { transform-box: fill-box; transform-origin: 50% 45%; animation: blink 8s infinite; }
        @keyframes blink {
          0%, 24% { transform: scaleY(1); animation-timing-function: cubic-bezier(0.6, 0, 1, 1); }
          25% { transform: scaleY(0.1); animation-timing-function: cubic-bezier(0, 0, 0.3, 1); }
          27%, 79% { transform: scaleY(1); animation-timing-function: cubic-bezier(0.6, 0, 1, 1); }
          80% { transform: scaleY(0.1); animation-timing-function: cubic-bezier(0, 0, 0.3, 1); }
          82%, 100% { transform: scaleY(1); }
        }
        .ear { transform-box: fill-box; transform-origin: 0% 50%; animation: ear 8s infinite ease-in-out; }
        @keyframes ear {
          0%, 47%, 64%, 100% { transform: rotate(0deg); }
          51% { transform: rotate(-14deg); }
          55% { transform: rotate(8deg); }
          59% { transform: rotate(-4deg); }
        }
        @media (prefers-reduced-motion: reduce) { * { animation: none !important; } }
      </style>
      <rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)" filter="url(#shadow)"/>
      <rect x="100" y="100" width="824" height="824" rx="185" fill="none" stroke="\(hex(rim))" stroke-width="20" clip-path="url(#tile)"/>
      <g transform="matrix(\(String(format: "%.4f 0 0 %.4f %.2f %.2f", m.a, m.d, m.tx, m.ty)))">
        <g class="char">
          <path class="ear" d="\(ear)" fill="#FFFFFF"/>
          <path d="\(body)" fill="#FFFFFF"/>
          <path d="\(earLine)" fill="\(ink)" stroke="\(ink)" stroke-width="\(Int(inkSpread))" stroke-linejoin="round"/>
          <g clip-path="url(#skin)">
            <g class="face">
              <path d="\(arm)" fill="\(ink)" stroke="\(ink)" stroke-width="\(Int(inkSpread))" stroke-linejoin="round"/>
              <path d="\(wink)" fill="\(ink)" stroke="\(ink)" stroke-width="\(Int(inkSpread))" stroke-linejoin="round"/>
              <path class="eye" d="\(eye)" fill="\(ink)" stroke="\(ink)" stroke-width="\(Int(inkSpread))" stroke-linejoin="round"/>
            </g>
          </g>
        </g>
      </g>
    </svg>

    """
}

// MARK: Output

func write(_ data: Data, _ path: String) throws { try data.write(to: root.appendingPathComponent(path)) }

if args.count > 1 {
    let dir = URL(fileURLWithPath: args[1])
    try png(render(px: 1024)).write(to: dir.appendingPathComponent("icon.png"))
    for p in [64, 32, 16] { try png(render(px: p)).write(to: dir.appendingPathComponent("icon-\(p).png")) }
    try animatedSVG().write(to: dir.appendingPathComponent("icon-animated.svg"), atomically: true, encoding: .utf8)
    exit(0)
}

try write(png(render(px: 1024)), "docs/logo/stitchy-icon-1024.png")
try animatedSVG().write(to: root.appendingPathComponent("docs/logo/stitchy-icon-animated.svg"), atomically: true, encoding: .utf8)
try write(png(render(px: 256)), "docs/icon.png")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try png(render(px: base * scale)).write(to: iconset.appendingPathComponent(name))
    }
}
let out = root.appendingPathComponent("Stitchy/Resources/AppIcon.icns")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try task.run()
task.waitUntilExit()
print(task.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
print("Wrote docs/logo")
