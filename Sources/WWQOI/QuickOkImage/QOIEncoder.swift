//
//  QOIEncoder.swift
//  WWQOI
//
//  Created by William.Weng on 2026/4/9.
//

import Foundation
import CoreGraphics

// MARK: - QOI編碼工具 (壓縮)
extension WWQOI {
    
    struct Encoder: Sendable {}
}

// MARK: - 公開工具
extension WWQOI.Encoder {
    
    /// 將圖片壓縮成.qoi
    /// - Parameters:
    ///   - cgImage: CGImage
    ///   - colorSpace: WWQOI.ColorSpace
    /// - Returns: Data
    func execute(with cgImage: CGImage, colorSpace: WWQOI.ColorSpace = .sRGBLinearAlpha) throws -> Data {
        
        let buffer = try cgImage.toRGBA()
        let data = try encode(buffer, colorSpace: colorSpace)
        
        return data
    }
}

// MARK: - 小工具
private extension WWQOI.Encoder {
    
    /// 將圖片資料壓縮成.qoi
    /// - Parameters:
    ///   - buffer: WWQOI.RGBA8Buffer
    ///   - colorSpace: WWQOI.ColorSpace
    /// - Returns: Data
    func encode(_ buffer: WWQOI.RGBA8Buffer, colorSpace: WWQOI.ColorSpace = .sRGBLinearAlpha) throws -> Data {
        
        let header = WWQOI.QOIHeader(width: UInt32(buffer.width), height: UInt32(buffer.height), channels: 4, colorSpace: colorSpace.rawValue)
        let image = WWQOI.Image(header: header, pixels: Data(buffer.pixels))
        
        return try encode(image)
    }
    
    /// 將圖片資料壓縮成.qoi
    /// - Parameter image: WWQOI.QOIImage
    /// - Returns: Data
    func encode(_ image: WWQOI.Image) throws -> Data {
        try encode(pixels: image.pixels, width: image.header.width, height: image.header.height, channels: image.header.channels, colorSpace: image.header.colorSpace)
    }
    
    /// 將圖片資料壓縮成.qoi
    /// - Parameters:
    ///   - pixels: Data
    ///   - width: UInt32
    ///   - height: UInt32
    ///   - channels: UInt8
    ///   - colorSpace: UInt8
    /// - Returns: Data
    func encode(pixels: Data, width: UInt32, height: UInt32, channels: UInt8, colorSpace: UInt8) throws -> Data {

        guard let channelsType = WWQOI.Channels(rawValue: channels) else { throw WWQOI.EncodeError.pixelDataSizeMismatch }

        let stride = Int(channels)
        let (count, overflow) = Int(width).multipliedReportingOverflow(by: Int(height))
        
        guard width > 0, height > 0, !overflow, pixels.count == count * stride else { throw WWQOI.EncodeError.pixelDataSizeMismatch }

        var output = Data.estimateQOIBuffer(pixelCount: width * height)
        writeHeader(to: &output, width: width, height: height, channels: channels, colorSpace: colorSpace)

        pixels.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in

            let input = raw.bindMemory(to: UInt8.self)
            let lastOffset = input.count - stride

            var index = Array(repeating: WWQOI.Pixel.new, count: WWQOI.Constant.indexTableSize)
            var previous = WWQOI.Pixel.start
            var run = 0

            for offset in Swift.stride(from: 0, to: input.count, by: stride) {

                let pixel = WWQOI.Pixel.recover(from: input, offset: offset, channelsType: channelsType)

                if pixel == previous {
                    run += 1
                    if (run == WWQOI.Constant.maxRunLength || offset == lastOffset) { flushRun(&run, output: &output) }
                    continue
                }

                flushRun(&run, output: &output)

                let indexPosition = pixel.hashIndex

                if index[indexPosition] == pixel {
                    output.append(WWQOI.OperationCode.index.rawValue | UInt8(indexPosition))
                    previous = pixel
                    continue
                }

                index[indexPosition] = pixel

                switch pixel.parseEncodeType(by: previous) {
                case .rgba: pixel.appendChunk(to: &output, hasAlpha: true)
                case .rgb: pixel.appendChunk(to: &output, hasAlpha: false)
                case let .diff(r, g, b): appendDiffChunk(to: &output, deltaRed: r, deltaGreen: g, deltaBlue: b)
                case let .luma(g, rg, bg): appendLumaChunk(to: &output, deltaGreen: g, deltaRed_deltaGreen: rg, deltaBlue_deltaGreen: bg)
                }

                previous = pixel
            }
        }

        output.append(contentsOf: WWQOI.Constant.endMarker)
        return output
    }
    
    /// 寫入Header (順序要對)
    /// - Parameters:
    ///   - output: Data
    ///   - width: UInt32
    ///   - height: UInt32
    ///   - channels: UInt8
    ///   - colorSpace: UInt8
    func writeHeader(to output: inout Data, width: UInt32, height: UInt32, channels: UInt8, colorSpace: UInt8) {
        output.append(contentsOf: WWQOI.Constant.magicHex)
        width.write(to: &output)
        height.write(to: &output)
        output.append(channels)
        output.append(colorSpace)
    }
    
    /// 把run歸零 (0~62)
    /// - Parameters:
    ///   - run: Int
    ///   - output: Data
    func flushRun(_ run: inout Int, output: inout Data) {
        
        if (run < 1) { return }
        
        output.append(WWQOI.OperationCode.run.rawValue | UInt8(run - 1))
        run = 0
    }
    
    /// 加入Diff型式的資料
    /// - Parameters:
    ///   - output: Data
    ///   - deltaRed: Int
    ///   - deltaGreen: Int
    ///   - deltaBlue: Int
    func appendDiffChunk(to output: inout Data, deltaRed: Int, deltaGreen: Int, deltaBlue: Int) {
        output.append(WWQOI.OperationCode.diff.rawValue | UInt8(deltaRed + 2) << 4 | UInt8(deltaGreen + 2) << 2 | UInt8(deltaBlue + 2))
    }
    
    /// 加入Luam型式的資料
    /// - Parameters:
    ///   - output: Data
    ///   - deltaGreen: Int
    ///   - deltaRed_deltaGreen: Int
    ///   - deltaBlue_deltaGreen: Int
    func appendLumaChunk(to output: inout Data, deltaGreen: Int, deltaRed_deltaGreen: Int, deltaBlue_deltaGreen: Int) {
        output.append(WWQOI.OperationCode.luma.rawValue | UInt8(deltaGreen + 32))
        output.append(UInt8(deltaRed_deltaGreen + 8) << 4 | UInt8(deltaBlue_deltaGreen + 8))
    }
}

