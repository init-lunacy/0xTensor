import Accelerate
import Foundation

/// Hears whether a speaker has finished or only paused, from how the words were said.
/// Smart Turn v3.2 (BSD-2-Clause): a Whisper Tiny encoder and a small classifier.
/// It runs on the CPU, beside the language model, and only when somebody goes quiet.
actor SmartTurn {
    static let shared = SmartTurn()
    private static let window = 128_000 // 8 seconds at 16 kHz
    private static let width = 384, frames = 400

    private struct Layer { let weight: [Float], bias: [Float]; let input: Int, output: Int }
    private struct Norm { let scale, bias: [Float] }
    private struct Block { let before, after: Norm; let q, k, v, out, up, down: Layer }
    private struct Network {
        let mel: [Float], conv1, conv2: Layer, positions: [Float]
        let blocks: [Block], norm: Norm, pool1, pool2, head1: Layer, headNorm: Norm, head2, head3: Layer
        let fourier: [Float]
    }
    private var network: Network?
    private var missing = false

    static var installed: Bool { file != nil }
    private static var file: URL? { Bundle.main.url(forResource: "SmartTurn", withExtension: "bin") }

    func prepare() { _ = load(Self.file) }

    @discardableResult func load(_ url: URL?) -> Bool {
        guard network == nil, !missing else { return network != nil }
        network = url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }.flatMap(Self.read)
        missing = network == nil
        return !missing
    }

    /// The probability that the turn is over. Takes 16 kHz mono PCM16 ending in a short silence.
    func finished(_ pcm: Data) -> Double? {
        guard load(Self.file), let network else { return nil }
        return Double(Self.run(network, pcm))
    }

    /// Sound to spectrogram, through the encoder, to one weighted average, to one number.
    private static func run(_ net: Network, _ pcm: Data) -> Float {
        var x = gelu(convolve(net.conv1, features(net, pcm), channels: 80, stride: 1))
        x = gelu(convolve(net.conv2, x, channels: width, stride: 2))
        x = vDSP.add(x, net.positions)
        for block in net.blocks {
            x = vDSP.add(x, attend(block, normalize(x, block.before)))
            x = vDSP.add(x, apply(block.down, gelu(apply(block.up, normalize(x, block.after)))))
        }
        x = normalize(x, net.norm)
        var attention = apply(net.pool2, vForce.tanh(apply(net.pool1, x)))
        softmax(&attention, width: frames)
        let pooled = product(attention, x, rows: 1, inner: frames, columns: width)
        let hidden = gelu(normalize(apply(net.head1, pooled), net.headNorm))
        return 1 / (1 + exp(-apply(net.head3, gelu(apply(net.head2, hidden)))[0]))
    }

    private static func read(_ data: Data) -> Network? {
        guard data.count == 8_649_364, data.prefix(4) == Data("STv3".utf8) else { return nil }
        var at = 4
        func floats(_ count: Int) -> [Float] {
            defer { at += count * 4 }
            return [Float](unsafeUninitializedCapacity: count) { target, size in
                size = data.copyBytes(to: target, from: (data.startIndex + at)..<(data.startIndex + at + count * 4)) / 4
            }
        }
        func layer(_ input: Int, _ output: Int, biased: Bool = true) -> Layer {
            let scale = floats(output)
            let weight = data.withUnsafeBytes { raw -> [Float] in
                let bytes = raw.baseAddress!.advanced(by: at).assumingMemoryBound(to: Int8.self)
                return [Float](unsafeUninitializedCapacity: input * output) { target, size in
                    vDSP_vflt8(bytes, 1, target.baseAddress!, 1, vDSP_Length(input * output))
                    for row in 0..<input {
                        let line = target.baseAddress! + row * output
                        vDSP_vmul(line, 1, scale, 1, line, 1, vDSP_Length(output))
                    }
                    size = input * output
                }
            }
            at += input * output
            return Layer(weight: weight, bias: biased ? floats(output) : [], input: input, output: output)
        }
        func norm(_ count: Int) -> Norm { Norm(scale: floats(count), bias: floats(count)) }
        let mel = floats(201 * 80), conv1 = layer(240, width), conv2 = layer(width * 3, width)
        let positions = floats(frames * width)
        let blocks = (0..<4).map { _ -> Block in
            let before = norm(width), q = layer(width, width), k = layer(width, width, biased: false)
            let v = layer(width, width), out = layer(width, width), after = norm(width)
            return Block(before: before, after: after, q: q, k: k, v: v, out: out,
                         up: layer(width, 1536), down: layer(1536, width))
        }
        let last = norm(width), pool1 = layer(width, 256), pool2 = layer(256, 1)
        let head1 = layer(width, 256), headNorm = norm(256), head2 = layer(256, 64), head3 = layer(64, 1)
        guard at == data.count else { return nil }
        // 400-point real Fourier transform with its periodic Hann window, as one matrix.
        var fourier = [Float](repeating: 0, count: 400 * 402)
        for n in 0..<400 {
            let hann = 0.5 - 0.5 * cos(2 * Double.pi * Double(n) / 400)
            for k in 0...200 {
                let angle = 2 * Double.pi * Double(n * k % 400) / 400
                fourier[n * 402 + k] = Float(hann * cos(angle))
                fourier[n * 402 + 201 + k] = Float(hann * sin(angle))
            }
        }
        return Network(mel: mel, conv1: conv1, conv2: conv2, positions: positions, blocks: blocks, norm: last,
                       pool1: pool1, pool2: pool2, head1: head1, headNorm: headNorm, head2: head2, head3: head3,
                       fourier: fourier)
    }

    private static func product(_ a: [Float], _ b: [Float], rows: Int, inner: Int, columns: Int) -> [Float] {
        [Float](unsafeUninitializedCapacity: rows * columns) { target, size in
            vDSP_mmul(a, 1, b, 1, target.baseAddress!, 1, vDSP_Length(rows), vDSP_Length(columns), vDSP_Length(inner))
            size = rows * columns
        }
    }

    private static func apply(_ layer: Layer, _ x: [Float]) -> [Float] {
        let rows = x.count / layer.input
        var y = product(x, layer.weight, rows: rows, inner: layer.input, columns: layer.output)
        if !layer.bias.isEmpty {
            y.withUnsafeMutableBufferPointer { y in
                for row in 0..<rows {
                    let line = y.baseAddress! + row * layer.output
                    vDSP_vadd(line, 1, layer.bias, 1, line, 1, vDSP_Length(layer.output))
                }
            }
        }
        return y
    }

    private static func normalize(_ x: [Float], _ norm: Norm) -> [Float] {
        let width = norm.scale.count, count = vDSP_Length(width)
        var y = x
        y.withUnsafeMutableBufferPointer { y in
            for row in 0..<(x.count / width) {
                let line = y.baseAddress! + row * width
                var mean: Float = 0, square: Float = 0
                vDSP_meanv(line, 1, &mean, count)
                mean = -mean
                vDSP_vsadd(line, 1, &mean, line, 1, count)
                vDSP_measqv(line, 1, &square, count)
                var scale = 1 / (square + 1e-5).squareRoot()
                vDSP_vsmul(line, 1, &scale, line, 1, count)
                vDSP_vma(line, 1, norm.scale, 1, norm.bias, 1, line, 1, count)
            }
        }
        return y
    }

    /// x · Φ(x), with the error function from Abramowitz and Stegun 7.1.26.
    private static func gelu(_ x: [Float]) -> [Float] {
        let z = vDSP.multiply(Float(0.5).squareRoot(), vDSP.absolute(x))
        let t = vForce.reciprocal(vDSP.add(1, vDSP.multiply(0.3275911, z)))
        let series = vDSP.evaluatePolynomial(usingCoefficients: [1.061405429, -1.453152027, 1.421413741, -0.284496736, 0.254829592, 0], withVariables: t)
        let tail = vDSP.multiply(series, vForce.exp(vDSP.negative(vDSP.square(z)))) // 1 - erf(z)
        // For positive x this is x - x·tail/2, and for negative x it is x·tail/2.
        return vDSP.subtract(vDSP.multiply(0.5, vDSP.add(x, vDSP.absolute(x))),
                             vDSP.multiply(0.5, vDSP.multiply(vDSP.absolute(x), tail)))
    }

    /// One-dimensional convolution, three wide and padded, as a matrix product over unfolded frames.
    private static func convolve(_ layer: Layer, _ x: [Float], channels: Int, stride: Int) -> [Float] {
        let length = x.count / channels, rows = length / stride
        var unfolded = [Float](repeating: 0, count: rows * channels * 3)
        for row in 0..<rows {
            for tap in 0..<3 {
                let source = row * stride + tap - 1
                guard (0..<length).contains(source) else { continue }
                for c in 0..<channels { unfolded[row * channels * 3 + c * 3 + tap] = x[source * channels + c] }
            }
        }
        return apply(layer, unfolded)
    }

    private static func softmax(_ x: inout [Float], width: Int) {
        for row in 0..<(x.count / width) {
            let range = (row * width)..<((row + 1) * width)
            let peak = x[range].max()!
            let raised = vForce.exp(vDSP.add(-peak, x[range]))
            x.replaceSubrange(range, with: vDSP.divide(raised, vDSP.sum(raised)))
        }
    }

    /// The last eight seconds as a normalized log-mel spectrogram, the way Whisper expects it.
    private static func features(_ net: Network, _ pcm: Data) -> [Float] {
        let recent = pcm.suffix(window * 2)
        var samples = [Float](repeating: 0, count: window)
        let start = window - recent.count / 2
        recent.withUnsafeBytes { raw in
            for i in 0..<(recent.count / 2) {
                samples[start + i] = Float(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32768
            }
        }
        let mean = vDSP.mean(samples)
        samples = vDSP.add(-mean, samples)
        samples = vDSP.multiply(1 / (vDSP.meanSquare(samples) + 1e-7).squareRoot(), samples)
        let padded = samples[1...200].reversed() + samples + samples[(window - 201)..<(window - 1)].reversed()
        var framed = [Float]()
        framed.reserveCapacity(800 * 400)
        for frame in 0..<800 { framed += padded[(frame * 160)..<(frame * 160 + 400)] }
        let waves = product(framed, net.fourier, rows: 800, inner: 400, columns: 402)
        var power = [Float](repeating: 0, count: 800 * 201)
        for frame in 0..<800 {
            for k in 0..<201 {
                let real = waves[frame * 402 + k], imaginary = waves[frame * 402 + 201 + k]
                power[frame * 201 + k] = real * real + imaginary * imaginary
            }
        }
        let mel = product(power, net.mel, rows: 800, inner: 201, columns: 80)
        let logs = vForce.log10(vDSP.threshold(mel, to: 1e-10, with: .clampToThreshold))
        let floor = vDSP.maximum(logs) - 8
        return vDSP.multiply(0.25, vDSP.add(4, vDSP.threshold(logs, to: floor, with: .clampToThreshold)))
    }

    /// Self-attention with six heads.
    private static func attend(_ block: Block, _ x: [Float]) -> [Float] {
        let heads = 6, size = width / heads
        let q = apply(block.q, x), k = apply(block.k, x), v = apply(block.v, x)
        var joined = [Float](repeating: 0, count: x.count)
        for head in 0..<heads {
            func slice(_ source: [Float]) -> [Float] {
                var part = [Float]()
                part.reserveCapacity(frames * size)
                for row in 0..<frames { part += source[(row * width + head * size)..<(row * width + (head + 1) * size)] }
                return part
            }
            let keys = slice(k)
            var turned = [Float](repeating: 0, count: keys.count)
            vDSP_mtrans(keys, 1, &turned, 1, vDSP_Length(size), vDSP_Length(frames))
            var weights = product(slice(q), turned, rows: frames, inner: size, columns: frames)
            weights = vDSP.multiply(1 / Float(size).squareRoot(), weights)
            softmax(&weights, width: frames)
            let mixed = product(weights, slice(v), rows: frames, inner: frames, columns: size)
            for row in 0..<frames {
                joined.replaceSubrange((row * width + head * size)..<(row * width + (head + 1) * size),
                                       with: mixed[(row * size)..<((row + 1) * size)])
            }
        }
        return apply(block.out, joined)
    }
}
