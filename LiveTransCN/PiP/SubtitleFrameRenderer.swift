import Foundation
import UIKit
import CoreGraphics
import CoreMedia
import CoreVideo

/// Renders crisp RTL Arabic subtitle cards (with optional Chinese source line & live dot)
/// into CMSampleBuffers for Picture-in-Picture (PiP) overlay over livestream apps.
final class SubtitleFrameRenderer {
    let width: Int
    let height: Int
    private var frameIndex: Int64 = 0
    private var formatDescription: CMVideoFormatDescription?

    init(width: Int = 960, height: Int = 280) {
        self.width = width
        self.height = height
    }

    func makeSampleBuffer(
        arabicText: String,
        chineseText: String?,
        statusText: String?,
        isListening: Bool,
        fontSize: CGFloat = 34,
        backgroundOpacity: CGFloat = 0.90,
        showChineseLine: Bool = true
    ) -> CMSampleBuffer? {
        guard let pixelBuffer = createPixelBuffer(
            arabicText: arabicText,
            chineseText: chineseText,
            statusText: statusText,
            isListening: isListening,
            fontSize: fontSize,
            backgroundOpacity: backgroundOpacity,
            showChineseLine: showChineseLine
        ) else {
            return nil
        }

        if formatDescription == nil {
            var desc: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescriptionOut: &desc
            )
            formatDescription = desc
        }
        guard let formatDescription else { return nil }

        // Use monotonically increasing presentation timestamps at 2 fps
        let pts = CMTime(value: frameIndex, timescale: 2)
        frameIndex += 1
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 2),
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let buffer = sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) as? [NSMutableDictionary],
           let dict = attachments.first {
            dict[kCMSampleAttachmentKey_DisplayImmediately as NSString] = true
        }
        return buffer
    }

    private func createPixelBuffer(
        arabicText: String,
        chineseText: String?,
        statusText: String?,
        isListening: Bool,
        fontSize: CGFloat,
        backgroundOpacity: CGFloat,
        showChineseLine: Bool
    ) -> CVPixelBuffer? {
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else {
            return nil
        }

        // Flip into UIKit top-left coordinates so NSAttributedString draws RTL Arabic crisply.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)

        // Background
        let bgColor = UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: max(0.55, min(1.0, backgroundOpacity)))
        bgColor.setFill()
        UIBezierPath(rect: bounds).fill()

        // Subtle emerald top accent line
        let accentRect = CGRect(x: 0, y: 0, width: width, height: 6)
        (isListening
            ? UIColor(red: 0.10, green: 0.82, blue: 0.60, alpha: 1.0)
            : UIColor(red: 0.96, green: 0.68, blue: 0.22, alpha: 0.9)
        ).setFill()
        UIBezierPath(rect: accentRect).fill()

        // Status badge (top-right RTL)
        let dotColor = isListening
            ? UIColor(red: 0.16, green: 0.90, blue: 0.62, alpha: 1.0)
            : UIColor(red: 0.96, green: 0.68, blue: 0.22, alpha: 1.0)
        dotColor.setFill()
        let dotRect = CGRect(x: width - 46, y: 24, width: 16, height: 16)
        UIBezierPath(ovalIn: dotRect).fill()

        let badgeTitle = statusText ?? (isListening ? "مباشر • ترجملي لايف" : "جاهز للترجمة")
        let badgeParagraph = NSMutableParagraphStyle()
        badgeParagraph.alignment = .right
        badgeParagraph.baseWritingDirection = .rightToLeft
        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: UIColor(white: 0.82, alpha: 0.95),
            .paragraphStyle: badgeParagraph
        ]
        (badgeTitle as NSString).draw(
            in: CGRect(x: 32, y: 18, width: width - 90, height: 34),
            withAttributes: badgeAttrs
        )

        // Optional Chinese source line
        let hasChinese = showChineseLine && !(chineseText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        var arabicTopY: CGFloat = 68
        if hasChinese, let cn = chineseText {
            let cnParagraph = NSMutableParagraphStyle()
            cnParagraph.alignment = .center
            cnParagraph.lineBreakMode = .byTruncatingHead
            let cnAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24, weight: .medium),
                .foregroundColor: UIColor(red: 0.62, green: 0.78, blue: 0.96, alpha: 0.92),
                .paragraphStyle: cnParagraph
            ]
            (cn as NSString).draw(
                in: CGRect(x: 36, y: 58, width: width - 72, height: 38),
                withAttributes: cnAttrs
            )
            arabicTopY = 100
        }

        // Main Egyptian Arabic subtitle text (RTL, auto-scaled slightly for longer sentences)
        let trimmedAR = arabicText.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayAR = trimmedAR.isEmpty ? "افتح أي لايف صيني وهتظهر الترجمة بالمصري هنا..." : trimmedAR
        let dynamicSize: CGFloat = {
            if displayAR.count > 75 { return max(28, fontSize * 0.82) }
            if displayAR.count > 48 { return max(32, fontSize * 0.92) }
            return fontSize + 10
        }()

        let arParagraph = NSMutableParagraphStyle()
        arParagraph.alignment = .center
        arParagraph.baseWritingDirection = .rightToLeft
        arParagraph.lineSpacing = 6
        arParagraph.lineBreakMode = .byWordWrapping

        let arAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: dynamicSize, weight: .bold),
            .foregroundColor: UIColor.white,
            .paragraphStyle: arParagraph
        ]

        let maxRect = CGRect(x: 36, y: arabicTopY, width: width - 72, height: height - arabicTopY - 24)
        let measured = (displayAR as NSString).boundingRect(
            with: maxRect.size,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: arAttrs,
            context: nil
        )
        let centeredY = max(arabicTopY, arabicTopY + (maxRect.height - measured.height) / 2.0)
        (displayAR as NSString).draw(
            in: CGRect(x: maxRect.minX, y: centeredY, width: maxRect.width, height: maxRect.height),
            withAttributes: arAttrs
        )

        return buffer
    }
}
