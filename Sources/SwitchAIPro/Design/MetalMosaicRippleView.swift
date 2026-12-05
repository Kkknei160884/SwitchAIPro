import AppKit
import Metal
import MetalKit
import SwiftUI

struct RippleImpulse: Equatable {
    var normalizedOrigin: SIMD2<Float> = SIMD2<Float>(0.5, 0.35)
    var triggerToken: Int = 0
}

/// GPU-accelerated Metal Mosaic & Halftone Ripple Backdrop tuned to Airbnb's airy white canvas
/// with whisper-soft pastel lavender (`淡薰衣草紫`) micro-ripples.
struct MetalMosaicRippleView: NSViewRepresentable {
    let isDark: Bool
    let isPanelVisible: Bool
    let activeAgentIntensity: Float
    let pointerLocation: CGPoint?
    let impulse: RippleImpulse

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mtkView.layer?.isOpaque = false
        mtkView.framebufferOnly = true
        mtkView.preferredFramesPerSecond = 60
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = !isPanelVisible

        context.coordinator.setup(with: mtkView)
        mtkView.delegate = context.coordinator
        return mtkView
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        nsView.isPaused = !isPanelVisible
        context.coordinator.isDark = isDark
        context.coordinator.activityLevel = activeAgentIntensity
        context.coordinator.updatePointer(pointerLocation, in: nsView.bounds.size)
        context.coordinator.registerImpulse(impulse)
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private var device: MTLDevice?
        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?

        var isDark: Bool = false
        var activityLevel: Float = 0.2

        private var startTime: CFTimeInterval = CACurrentMediaTime()
        private var lastFrameTime: CFTimeInterval = CACurrentMediaTime()

        private var currentPointerUV = SIMD2<Float>(-2.0, -2.0)
        private var smoothedPointerUV = SIMD2<Float>(-2.0, -2.0)
        private var pointerEnergy: Float = 0.0

        private var lastImpulseToken: Int = 0
        private var shockwaveOriginUV = SIMD2<Float>(0.5, 0.35)
        private var shockwaveStartTime: Float = -10.0

        private struct Uniforms {
            var resolution: SIMD2<Float>
            var pointerUV: SIMD2<Float>
            var shockOriginUV: SIMD2<Float>
            var time: Float
            var shockElapsed: Float
            var pointerEnergy: Float
            var isDark: Float
            var activity: Float
            var pad: Float
        }

        func setup(with view: MTKView) {
            guard let dev = view.device else { return }
            self.device = dev
            self.commandQueue = dev.makeCommandQueue()

            do {
                let library = try dev.makeLibrary(source: Self.shaderSource, options: nil)
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = library.makeFunction(name: "mosaicVertex")
                desc.fragmentFunction = library.makeFunction(name: "mosaicFragment")
                desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
                desc.colorAttachments[0].isBlendingEnabled = true
                desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
                desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                desc.colorAttachments[0].sourceAlphaBlendFactor = .one
                desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
                self.pipelineState = try dev.makeRenderPipelineState(descriptor: desc)
            } catch {
                self.pipelineState = nil
            }
        }

        func updatePointer(_ pt: CGPoint?, in size: CGSize) {
            guard let pt, size.width > 1, size.height > 1 else {
                currentPointerUV = SIMD2<Float>(-2.0, -2.0)
                return
            }
            let nx = Float(pt.x / size.width)
            let ny = Float(pt.y / size.height)
            let nextUV = SIMD2<Float>(nx, ny)
            if currentPointerUV.x >= 0 {
                let delta = simd_distance(nextUV, currentPointerUV)
                pointerEnergy = min(1.0, pointerEnergy + delta * 8.0)
            } else {
                smoothedPointerUV = nextUV
                pointerEnergy = 0.40
            }
            currentPointerUV = nextUV
        }

        func registerImpulse(_ impulse: RippleImpulse) {
            guard impulse.triggerToken != lastImpulseToken else { return }
            lastImpulseToken = impulse.triggerToken
            shockwaveOriginUV = impulse.normalizedOrigin
            shockwaveStartTime = Float(CACurrentMediaTime() - startTime)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pipelineState,
                  let commandQueue,
                  let drawable = view.currentDrawable,
                  let rpd = view.currentRenderPassDescriptor else { return }

            let now = CACurrentMediaTime()
            let dt = Float(min(max(now - lastFrameTime, 0.001), 0.1))
            lastFrameTime = now
            let t = Float(now - startTime)

            if currentPointerUV.x >= 0 {
                smoothedPointerUV += (currentPointerUV - smoothedPointerUV) * min(1.0, dt * 16.0)
                pointerEnergy = max(0.24, pointerEnergy * exp(-dt * 2.6))
            } else {
                pointerEnergy *= exp(-dt * 3.2)
            }

            var uniforms = Uniforms(
                resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                pointerUV: smoothedPointerUV,
                shockOriginUV: shockwaveOriginUV,
                time: t,
                shockElapsed: t - shockwaveStartTime,
                pointerEnergy: pointerEnergy,
                isDark: isDark ? 1.0 : 0.0,
                activity: activityLevel,
                pad: 0
            )

            guard let cmdBuf = commandQueue.makeCommandBuffer(),
                  let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: rpd) else { return }

            encoder.setRenderPipelineState(pipelineState)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()

            cmdBuf.present(drawable)
            cmdBuf.commit()
        }

        private static let shaderSource = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexOut {
            float4 position [[position]];
            float2 uv;
        };

        struct Uniforms {
            float2 resolution;
            float2 pointerUV;
            float2 shockOriginUV;
            float time;
            float shockElapsed;
            float pointerEnergy;
            float isDark;
            float activity;
            float pad;
        };

        vertex VertexOut mosaicVertex(uint vid [[vertex_id]]) {
            float2 positions[4] = {
                float2(-1.0, -1.0),
                float2( 1.0, -1.0),
                float2(-1.0,  1.0),
                float2( 1.0,  1.0)
            };
            VertexOut out;
            out.position = float4(positions[vid], 0.0, 1.0);
            out.uv = float2(positions[vid].x * 0.5 + 0.5, 0.5 - positions[vid].y * 0.5);
            return out;
        }

        static inline float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        static inline float tileSDF(float2 p, float2 b, float r) {
            float2 d = abs(p) - b + r;
            return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r;
        }

        fragment float4 mosaicFragment(VertexOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
            float2 uv = in.uv;
            float aspect = u.resolution.x / max(u.resolution.y, 1.0);
            float2 pAspect = float2(uv.x * aspect, uv.y);
            float t = u.time;

            // Airbnb Clean White Canvas + Whisper-Soft Pale Lavender Mist
            float2 orb1 = float2(0.24 + 0.13 * sin(t * 0.32), 0.14 + 0.09 * cos(t * 0.28));
            float2 orb2 = float2(0.82 + 0.11 * cos(t * 0.30), 0.78 + 0.12 * sin(t * 0.36));

            float g1 = exp(-length(pAspect - float2(orb1.x * aspect, orb1.y)) * 2.5);
            float g2 = exp(-length(pAspect - float2(orb2.x * aspect, orb2.y)) * 2.6);

            // Light: 94% crisp white (#FCFCFE) + whisper-pale lavender (#F4F2FF)
            float3 baseLight = float3(0.990, 0.990, 0.996);
            float3 lavMistLight = float3(0.952, 0.944, 0.998);

            // Dark: Soft charcoal-indigo (#14141B) + muted lavender glow
            float3 baseDark = float3(0.082, 0.082, 0.108);
            float3 lavMistDark = float3(0.145, 0.132, 0.225);

            float3 bgLight = baseLight + (lavMistLight - baseLight) * ((g1 + g2 * 0.8) * 0.55);
            float3 bgDark = baseDark + (lavMistDark - baseDark) * ((g1 + g2 * 0.8) * 0.55);

            float3 col = mix(bgLight, bgDark, u.isDark);

            // Subtle, airy mosaic wave grid
            float cellPx = 24.0;
            float2 pixelPos = uv * u.resolution;
            float2 cellIndex = floor(pixelPos / cellPx);
            float2 cellLocal = (fract(pixelPos / cellPx) - 0.5);
            float2 cellCenterUV = (cellIndex + 0.5) * cellPx / u.resolution;
            float2 cellAspect = float2(cellCenterUV.x * aspect, cellCenterUV.y);

            float diagPhase = dot(cellIndex, float2(0.30, 0.24)) - t * (1.10 + u.activity * 0.65);
            float waveA = 0.5 + 0.5 * sin(diagPhase);
            float waveB = 0.5 + 0.5 * cos(length(cellAspect - float2(0.5 * aspect, 0.26)) * 10.0 - t * 1.30);
            float ambientWave = pow(waveA * waveB, 2.0) * (0.26 + 0.36 * u.activity);

            float pointerHeat = 0.0;
            if (u.pointerUV.x >= 0.0) {
                float2 ptrAspect = float2(u.pointerUV.x * aspect, u.pointerUV.y);
                float dPtr = length(cellAspect - ptrAspect);
                float wakeRing = exp(-pow((dPtr - 0.055) * 14.5, 2.0)) * 0.38;
                float wakeCore = exp(-dPtr * 7.8);
                pointerHeat = clamp((wakeCore + wakeRing) * u.pointerEnergy * 1.25, 0.0, 1.0);
            }

            float shockHeat = 0.0;
            if (u.shockElapsed >= 0.0 && u.shockElapsed < 2.2) {
                float2 originAspect = float2(u.shockOriginUV.x * aspect, u.shockOriginUV.y);
                float dShock = length(cellAspect - originAspect);
                float radius = u.shockElapsed * 0.58;
                float ring = exp(-pow((dShock - radius) * 18.0, 2.0));
                float fade = exp(-u.shockElapsed * 1.75);
                shockHeat = ring * fade * 0.85;
            }

            float cellNoise = hash21(cellIndex);
            float shimmer = 0.90 + 0.10 * sin(t * 3.5 + cellNoise * 6.2831);
            float heat = clamp((ambientWave * 0.44 + pointerHeat * 0.80 + shockHeat) * shimmer, 0.0, 1.0);

            float tileHalf = mix(0.09, 0.36, smoothstep(0.06, 0.88, heat));
            float tileRadius = mix(0.09, 0.13, heat);
            float dTile = tileSDF(cellLocal, float2(tileHalf), tileRadius);
            float tileMask = 1.0 - smoothstep(-0.04, 0.05, dTile);

            // Soft pastel lavender mosaic tint
            float3 tileLight = mix(float3(0.66, 0.62, 0.92), float3(0.56, 0.50, 0.95), heat);
            float3 tileDark  = mix(float3(0.58, 0.54, 0.88), float3(0.70, 0.66, 0.99), heat);

            float3 tileTint = mix(tileLight, tileDark, u.isDark);
            float baseDotAlpha = u.isDark > 0.5 ? 0.032 : 0.035;
            float activeTileAlpha = u.isDark > 0.5 ? 0.16 : 0.13;
            float alpha = tileMask * mix(baseDotAlpha, activeTileAlpha, smoothstep(0.05, 0.9, heat));

            float edgeFade = smoothstep(0.0, 0.07, uv.x) * smoothstep(1.0, 0.93, uv.x) *
                             smoothstep(0.0, 0.06, uv.y) * smoothstep(1.0, 0.94, uv.y);

            col = mix(col, tileTint, alpha * edgeFade);
            return float4(col, u.isDark > 0.5 ? 0.92 : 0.95);
        }
        """
    }
}
