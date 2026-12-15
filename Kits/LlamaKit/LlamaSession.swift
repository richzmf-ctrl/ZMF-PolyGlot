import Foundation
#if canImport(llama)
@_implementationOnly import llama
#endif

/// Thin, synchronous wrapper around llama.cpp for on-device chat inference.
/// Not thread-safe: drive it from a single serial context (the app's TutorEngine actor).
public final class LlamaSession {
    public enum ChatTemplate: String, Sendable {
        case chatml
        /// Qwen3 hybrid-reasoning models: thinking is disabled with an empty think block.
        case qwen3Hybrid = "chatml-qwen3-hybrid"
    }

    public struct Config: Sendable {
        public var modelPath: String
        public var contextLength: Int
        public var threads: Int
        public var gpuLayers: Int
        public var template: ChatTemplate
        public init(modelPath: String, contextLength: Int = 4096, threads: Int = max(2, ProcessInfo.processInfo.activeProcessorCount - 2),
                    gpuLayers: Int = 99, template: ChatTemplate = .chatml) {
            self.modelPath = modelPath
            self.contextLength = contextLength
            self.threads = threads
            self.gpuLayers = gpuLayers
            self.template = template
        }
    }

    public struct Message: Sendable {
        public var role: String
        public var content: String
        public init(role: String, content: String) { self.role = role; self.content = content }
    }

    public struct Stats: Sendable {
        public var promptTokens: Int
        public var generatedTokens: Int
        public var promptSeconds: Double
        public var generationSeconds: Double
        public var tokensPerSecond: Double { generationSeconds > 0 ? Double(generatedTokens) / generationSeconds : 0 }
    }

    public enum LlamaError: Error, LocalizedError {
        case unavailable, loadFailed(String), contextFailed, tokenizeFailed, decodeFailed(Int32)
        public var errorDescription: String? {
            switch self {
            case .unavailable: return "The local language model runtime (llama.cpp) is not available in this build (iOS Simulator builds exclude it)."
            case .loadFailed(let p): return "Could not load the model at \(p). It may be corrupt or too large for this device's memory."
            case .contextFailed: return "Could not create an inference context (likely insufficient memory)."
            case .tokenizeFailed: return "Tokenisation failed."
            case .decodeFailed(let c): return "Inference failed (code \(c))."
            }
        }
    }

    /// True when the llama.cpp framework is linked (physical-device builds).
    public static var isAvailable: Bool {
        #if canImport(llama)
        return true
        #else
        return false
        #endif
    }

    public let config: Config
    public private(set) var modelDescription: String = ""
    public private(set) var loadSeconds: Double = 0

    #if canImport(llama)
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private static let backendOnce: Void = { llama_backend_init() }()
    #endif

    public init(config: Config) throws {
        self.config = config
        #if canImport(llama)
        _ = LlamaSession.backendOnce
        let t0 = Date()
        var mp = llama_model_default_params()
        mp.n_gpu_layers = Int32(config.gpuLayers)
        guard let m = llama_model_load_from_file(config.modelPath, mp) else { throw LlamaError.loadFailed(config.modelPath) }
        model = m
        var cp = llama_context_default_params()
        cp.n_ctx = UInt32(config.contextLength)
        cp.n_batch = 512
        cp.n_ubatch = 512
        cp.n_threads = Int32(config.threads)
        cp.n_threads_batch = Int32(config.threads)
        guard let c = llama_init_from_model(m, cp) else {
            llama_model_free(m)
            model = nil
            throw LlamaError.contextFailed
        }
        ctx = c
        vocab = llama_model_get_vocab(m)
        var buf = [CChar](repeating: 0, count: 256)
        _ = llama_model_desc(m, &buf, buf.count)
        modelDescription = String(cString: buf)
        loadSeconds = Date().timeIntervalSince(t0)
        #else
        throw LlamaError.unavailable
        #endif
    }

    deinit {
        #if canImport(llama)
        if let ctx { llama_free(ctx) }
        if let model { llama_model_free(model) }
        #endif
    }

    /// Formats messages with the model's chat template (ChatML family for Qwen3).
    public func formatPrompt(_ messages: [Message]) -> String {
        var s = ""
        for m in messages {
            s += "<|im_start|>\(m.role)\n\(m.content)<|im_end|>\n"
        }
        s += "<|im_start|>assistant\n"
        if config.template == .qwen3Hybrid { s += "<think>\n\n</think>\n\n" }
        return s
    }

    /// Generates a reply. `onToken` receives text pieces; return false to stop early.
    @discardableResult
    public func generate(_ messages: [Message], maxTokens: Int = 512, temperature: Float = 0.7,
                         seed: UInt32 = 0xFFFF_FFFF, onToken: (String) -> Bool) throws -> Stats {
        #if canImport(llama)
        guard let ctx, let vocab else { throw LlamaError.contextFailed }
        llama_memory_clear(llama_get_memory(ctx), true)
        let prompt = formatPrompt(messages)
        var tokens = try tokenize(prompt, vocab: vocab)
        let budget = Int(llama_n_ctx(ctx)) - maxTokens - 8
        if tokens.count > budget { tokens = Array(tokens.suffix(max(budget, 16))) }

        let t0 = Date()
        var i = 0
        while i < tokens.count {
            let n = min(512, tokens.count - i)
            let rc: Int32 = tokens.withUnsafeMutableBufferPointer { p in
                llama_decode(ctx, llama_batch_get_one(p.baseAddress! + i, Int32(n)))
            }
            guard rc == 0 else { throw LlamaError.decodeFailed(rc) }
            i += n
        }
        let promptSeconds = Date().timeIntervalSince(t0)

        let sparams = llama_sampler_chain_default_params()
        guard let chain = llama_sampler_chain_init(sparams) else { throw LlamaError.contextFailed }
        defer { llama_sampler_free(chain) }
        llama_sampler_chain_add(chain, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.1, 0, 0))
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(40))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(0.9, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_min_p(0.05, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(seed))

        let t1 = Date()
        var generated = 0
        var pending = [UInt8]()
        var piece = [CChar](repeating: 0, count: 64)
        while generated < maxTokens {
            var tok = llama_sampler_sample(chain, ctx, -1)
            if llama_vocab_is_eog(vocab, tok) { break }
            generated += 1
            let n = llama_token_to_piece(vocab, tok, &piece, Int32(piece.count), 0, false)
            if n > 0 {
                pending.append(contentsOf: piece[0..<Int(n)].map { UInt8(bitPattern: $0) })
                if let s = String(bytes: pending, encoding: .utf8) {
                    pending.removeAll()
                    if !onToken(s) { break }
                } else if pending.count > 8 {
                    pending.removeAll()
                }
            }
            let rc = llama_decode(ctx, llama_batch_get_one(&tok, 1))
            guard rc == 0 else { throw LlamaError.decodeFailed(rc) }
        }
        return Stats(promptTokens: tokens.count, generatedTokens: generated,
                     promptSeconds: promptSeconds, generationSeconds: Date().timeIntervalSince(t1))
        #else
        throw LlamaError.unavailable
        #endif
    }

    #if canImport(llama)
    private func tokenize(_ text: String, vocab: OpaquePointer) throws -> [Int32] {
        let utf8 = Array(text.utf8CString)
        let len = Int32(utf8.count - 1)
        var out = [Int32](repeating: 0, count: Int(len) + 16)
        var n = llama_tokenize(vocab, utf8, len, &out, Int32(out.count), true, true)
        if n < 0 {
            out = [Int32](repeating: 0, count: Int(-n))
            n = llama_tokenize(vocab, utf8, len, &out, Int32(out.count), true, true)
        }
        guard n >= 0 else { throw LlamaError.tokenizeFailed }
        return Array(out.prefix(Int(n)))
    }
    #endif
}
