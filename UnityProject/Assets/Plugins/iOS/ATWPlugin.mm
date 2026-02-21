/**
 * ATWPlugin.mm
 *
 * Asynchronous TimeWarp (ATW) using IUnityGraphicsMetal.
 *
 * Triggered by GL.IssuePluginEvent from ATWController.cs (OnPostRender).
 *
 * Algorithm:
 *   1. Read qNow from IMUBridge (latest sensor pose)
 *   2. Read s_renderPose (pose at render time, set by ATWPlugin_SetRenderPose)
 *   3. delta = qNow ⊗ renderPose⁻¹
 *   4. Run Metal Compute Shader to warp each eye pixel:
 *        dir = unproject(px)
 *        dir_warped = delta * dir
 *        output[px] = sample(eyeRT, project(dir_warped))
 *   5. UI render texture is blended on top without warping
 *
 * C interface:
 *   UnityRenderingEvent ATWPlugin_GetRenderEventFunc()
 *   void ATWPlugin_SetRenderPose(float x, float y, float z, float w)
 *   void ATWPlugin_SetEyeTexture(void* mtlTexturePtr)    // called from C# each frame
 *   void ATWPlugin_SetUITexture(void* mtlTexturePtr)
 */

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <simd/simd.h>

#include "IUnityInterface.h"
#include "IUnityGraphics.h"
#include "IUnityGraphicsMetal.h"
#include "IUnityRenderingExtensions.h"

// Forward declaration (defined in IMUBridge.mm)
#ifdef __cplusplus
extern "C" {
#endif
simd_quatf IMUBridge_GetCurrentQuaternionInternal(void);
#ifdef __cplusplus
}
#endif

// ---------------------------------------------------------------------------
// Compute shader source (Metal Shading Language)
// ---------------------------------------------------------------------------

static NSString* const kATWComputeSource = @R"(
#include <metal_stdlib>
using namespace metal;

constant float PI = 3.14159265358979f;

// Rotate a direction vector by a quaternion
float3 quatRotate(float4 q, float3 v) {
    float3 t = 2.0 * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

// Project view direction → equirect UV
float2 dirToEquirectUV(float3 dir) {
    float u = (atan2(dir.z, dir.x) + PI) / (2.0 * PI);
    float v = acos(clamp(dir.y, -1.0f, 1.0f)) / PI;
    return float2(u, v);
}

struct ATWParams {
    float4 deltaQuat;    // delta rotation quaternion (x,y,z,w)
    float2 invSize;      // 1/width, 1/height
};

kernel void atwWarp(
    texture2d<float, access::sample>  srcTex  [[texture(0)]],
    texture2d<float, access::write>   dstTex  [[texture(1)]],
    constant ATWParams&               params  [[buffer(0)]],
    uint2                             gid     [[thread_position_in_grid]])
{
    if (gid.x >= dstTex.get_width() || gid.y >= dstTex.get_height()) return;

    // Screen → NDC [-1,1]
    float2 ndc = (float2(gid) + 0.5f) * params.invSize * 2.0f - 1.0f;

    // NDC → view direction (simple rectilinear unproject, FOV baked into ndc scale)
    float3 dir = normalize(float3(ndc.x, ndc.y, -1.0f));

    // Apply delta rotation
    float3 warpedDir = quatRotate(params.deltaQuat, dir);

    // Sample source texture
    constexpr sampler s(filter::linear, address::repeat);
    float2 uv = dirToEquirectUV(normalize(warpedDir));
    float4 colour = srcTex.sample(s, uv);

    dstTex.write(colour, gid);
}
)";

// ---------------------------------------------------------------------------
// Internal state
// ---------------------------------------------------------------------------

static IUnityGraphicsMetal*   g_metalInterface = nil;
static id<MTLDevice>          g_device         = nil;
static id<MTLComputePipelineState> g_pipeline  = nil;

static simd_quatf g_renderPose = {0.f, 0.f, 0.f, 1.f};  // identity

static id<MTLTexture> g_eyeTexture = nil;
static id<MTLTexture> g_uiTexture  = nil;

// ---------------------------------------------------------------------------
// Plugin lifecycle
// ---------------------------------------------------------------------------

static void UNITY_INTERFACE_API OnGraphicsDeviceEvent(UnityGfxDeviceEventType eventType)
{
    if (eventType == kUnityGfxDeviceEventInitialize)
    {
        g_device = g_metalInterface ? g_metalInterface->MetalDevice() : nil;
        if (!g_device) return;

        NSError* error = nil;
        id<MTLLibrary> lib = [g_device newLibraryWithSource:kATWComputeSource
                                                    options:nil
                                                      error:&error];
        if (error)
        {
            NSLog(@"[ATWPlugin] Compute shader compile error: %@", error);
            return;
        }

        id<MTLFunction> fn = [lib newFunctionWithName:@"atwWarp"];
        g_pipeline = [g_device newComputePipelineStateWithFunction:fn error:&error];
        if (error)
            NSLog(@"[ATWPlugin] Pipeline error: %@", error);
    }
    else if (eventType == kUnityGfxDeviceEventShutdown)
    {
        g_pipeline = nil;
        g_device   = nil;
    }
}

static IUnityInterfaces* g_unityInterfacesATW = nil;

// Called by Unity at plugin load (same .mm as VideoTextureBridge if combined,
// or standalone if shipped separately — guard with a flag)
__attribute__((constructor))
static void ATWPlugin_RegisterCallbacks(void)
{
    // Registration happens through UnityPluginLoad — see below
}

// ---------------------------------------------------------------------------
// Render event callback (called on the render thread by GL.IssuePluginEvent)
// ---------------------------------------------------------------------------

static void UNITY_INTERFACE_API OnRenderEvent(int eventId)
{
    if (eventId != 1) return;
    if (!g_metalInterface || !g_pipeline) return;
    if (!g_eyeTexture) return;

    // 1. Compute delta quaternion
    simd_quatf qNow    = IMUBridge_GetCurrentQuaternionInternal();
    simd_quatf qRender = g_renderPose;
    simd_quatf delta   = simd_mul(qNow, simd_inverse(qRender));

    // 2. Get command buffer from Unity Metal interface (already open for this frame)
    id<MTLCommandBuffer> cmdBuf = g_metalInterface->CurrentCommandBuffer();
    if (!cmdBuf) return;

    // 3. Create a temporary output texture matching the eye texture dimensions
    MTLTextureDescriptor* desc = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:g_eyeTexture.pixelFormat
                                     width:g_eyeTexture.width
                                    height:g_eyeTexture.height
                                 mipmapped:NO];
    desc.usage = MTLTextureUsageShaderWrite | MTLTextureUsageShaderRead;
    id<MTLTexture> warpedTex = [g_device newTextureWithDescriptor:desc];

    // 4. Encode compute pass
    id<MTLComputeCommandEncoder> enc = [cmdBuf computeCommandEncoder];
    [enc setComputePipelineState:g_pipeline];
    [enc setTexture:g_eyeTexture atIndex:0];
    [enc setTexture:warpedTex   atIndex:1];

    struct { simd_float4 deltaQuat; simd_float2 invSize; } params;
    params.deltaQuat = delta.vector;
    params.invSize   = simd_make_float2(
        1.0f / g_eyeTexture.width,
        1.0f / g_eyeTexture.height);
    [enc setBytes:&params length:sizeof(params) atIndex:0];

    MTLSize threadgroupSize = MTLSizeMake(8, 8, 1);
    MTLSize gridSize = MTLSizeMake(
        (g_eyeTexture.width  + 7) / 8,
        (g_eyeTexture.height + 7) / 8,
        1);
    [enc dispatchThreadgroups:gridSize threadsPerThreadgroup:threadgroupSize];
    [enc endEncoding];

    // 5. Blit warped result back into eye texture (in-place replacement)
    id<MTLBlitCommandEncoder> blit = [cmdBuf blitCommandEncoder];
    [blit copyFromTexture:warpedTex
             sourceSlice:0 sourceLevel:0
            sourceOrigin:MTLOriginMake(0,0,0)
              sourceSize:MTLSizeMake(g_eyeTexture.width, g_eyeTexture.height, 1)
               toTexture:g_eyeTexture
        destinationSlice:0 destinationLevel:0
       destinationOrigin:MTLOriginMake(0,0,0)];
    [blit endEncoding];

    // 6. UI composition on top (no warp — stays sharp)
    if (g_uiTexture)
    {
        // TODO: blend g_uiTexture over g_eyeTexture with alpha
        // Implement with a render pass + blend state if needed
    }
}

// ---------------------------------------------------------------------------
// C Interface
// ---------------------------------------------------------------------------

#ifdef __cplusplus
extern "C" {
#endif

UnityRenderingEvent ATWPlugin_GetRenderEventFunc(void)
{
    return OnRenderEvent;
}

void ATWPlugin_SetRenderPose(float x, float y, float z, float w)
{
    g_renderPose.vector = simd_make_float4(x, y, z, w);
}

void ATWPlugin_SetEyeTexture(void* mtlTexturePtr)
{
    g_eyeTexture = (__bridge id<MTLTexture>)mtlTexturePtr;
}

void ATWPlugin_SetUITexture(void* mtlTexturePtr)
{
    g_uiTexture = (__bridge id<MTLTexture>)mtlTexturePtr;
}

#ifdef __cplusplus
}
#endif

// Called by Unity runtime at plugin load (combined with VideoTextureBridge if merged)
void ATWPlugin_UnityPluginLoad(IUnityInterfaces* unityInterfaces)
{
    g_metalInterface = (IUnityGraphicsMetal*)unityInterfaces->GetInterface(
        UNITY_GET_INTERFACE_GUID(IUnityGraphicsMetal));

    IUnityGraphics* graphics = (IUnityGraphics*)unityInterfaces->GetInterface(
        UNITY_GET_INTERFACE_GUID(IUnityGraphics));
    if (graphics)
        graphics->RegisterDeviceEventCallback(OnGraphicsDeviceEvent);

    OnGraphicsDeviceEvent(kUnityGfxDeviceEventInitialize);
}
