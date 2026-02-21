/**
 * VideoTextureBridge.mm
 *
 * Zero-copy video texture pipeline:
 *   AVFoundation / VideoToolbox → CVPixelBuffer
 *   → CVMetalTextureCache → MTLTexture
 *   → Unity Texture2D.UpdateExternalTexture(ptr)
 *
 * C interface:
 *   void  VideoTextureBridge_StartSession(const char* urlCStr)
 *   void  VideoTextureBridge_StopSession()
 *   void* VideoTextureBridge_GetCurrentTexture()   // returns MTLTexture* (cast to void*)
 */

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>

// Unity plugin header — exposes IUnityGraphicsMetal
#include "IUnityInterface.h"
#include "IUnityGraphics.h"
#include "IUnityGraphicsMetal.h"

// ---------------------------------------------------------------------------
// Internal state
// ---------------------------------------------------------------------------

static AVPlayer*               g_player         = nil;
static AVPlayerItemVideoOutput* g_videoOutput   = nil;
static CVMetalTextureCacheRef  g_textureCache    = nil;
static id<MTLTexture>          g_currentMTLTex  = nil;
static CVMetalTextureRef       g_cvMetalTex     = nil;
static id<MTLDevice>           g_mtlDevice      = nil;

static IUnityInterfaces*       g_unityInterfaces = nil;
static IUnityGraphicsMetal*    g_metalInterface  = nil;

// ---------------------------------------------------------------------------
// Unity plugin lifecycle callbacks
// ---------------------------------------------------------------------------

static void UNITY_INTERFACE_API OnGraphicsDeviceEvent(UnityGfxDeviceEventType eventType)
{
    if (eventType == kUnityGfxDeviceEventInitialize)
    {
        g_metalInterface = (IUnityGraphicsMetal*)g_unityInterfaces->GetInterface(
            UNITY_GET_INTERFACE_GUID(IUnityGraphicsMetal));

        if (g_metalInterface)
        {
            g_mtlDevice = g_metalInterface->MetalDevice();

            // Create CVMetalTextureCache
            CVMetalTextureCacheCreate(
                kCFAllocatorDefault, nil, g_mtlDevice, nil, &g_textureCache);
        }
    }
    else if (eventType == kUnityGfxDeviceEventShutdown)
    {
        if (g_cvMetalTex)  { CFRelease(g_cvMetalTex);  g_cvMetalTex  = nil; }
        if (g_textureCache){ CFRelease(g_textureCache); g_textureCache = nil; }
        g_currentMTLTex  = nil;
        g_metalInterface = nil;
    }
}

// Called by Unity at plugin load
void UnityPluginLoad(IUnityInterfaces* unityInterfaces)
{
    g_unityInterfaces = unityInterfaces;
    IUnityGraphics* graphics = (IUnityGraphics*)unityInterfaces->GetInterface(
        UNITY_GET_INTERFACE_GUID(IUnityGraphics));
    if (graphics)
        graphics->RegisterDeviceEventCallback(OnGraphicsDeviceEvent);

    // Trigger init for the current device immediately
    OnGraphicsDeviceEvent(kUnityGfxDeviceEventInitialize);
}

void UnityPluginUnload()
{
    IUnityGraphics* graphics = (IUnityGraphics*)g_unityInterfaces->GetInterface(
        UNITY_GET_INTERFACE_GUID(IUnityGraphics));
    if (graphics)
        graphics->UnregisterDeviceEventCallback(OnGraphicsDeviceEvent);
}

// ---------------------------------------------------------------------------
// AVPlayerItemVideoOutput delegate (called each display link tick)
// ---------------------------------------------------------------------------

static void UpdateTexture(void)
{
    if (!g_videoOutput || !g_textureCache) return;

    CMTime currentTime = g_player ? g_player.currentTime : CMTimeMake(0, 1);
    if (![g_videoOutput hasNewPixelBufferForItemTime:currentTime]) return;

    CVPixelBufferRef pixelBuffer =
        [g_videoOutput copyPixelBufferForItemTime:currentTime itemTimeForDisplay:nil];
    if (!pixelBuffer) return;

    size_t width  = CVPixelBufferGetWidth(pixelBuffer);
    size_t height = CVPixelBufferGetHeight(pixelBuffer);

    // Release previous CVMetalTexture
    if (g_cvMetalTex) { CFRelease(g_cvMetalTex); g_cvMetalTex = nil; }

    CVReturn status = CVMetalTextureCacheCreateTextureFromImage(
        kCFAllocatorDefault,
        g_textureCache,
        pixelBuffer,
        nil,
        MTLPixelFormatBGRA8Unorm,   // Common YUV output; adjust if using 420v
        width,
        height,
        0,
        &g_cvMetalTex);

    CVPixelBufferRelease(pixelBuffer);

    if (status == kCVReturnSuccess && g_cvMetalTex)
        g_currentMTLTex = CVMetalTextureGetTexture(g_cvMetalTex);
}

// ---------------------------------------------------------------------------
// C Interface
// ---------------------------------------------------------------------------

#ifdef __cplusplus
extern "C" {
#endif

void VideoTextureBridge_StartSession(const char* urlCStr)
{
    NSString* urlStr = urlCStr ? [NSString stringWithUTF8String:urlCStr] : nil;
    if (!urlStr) return;

    NSURL* url = [NSURL URLWithString:urlStr];
    if (!url) url = [NSURL fileURLWithPath:urlStr];  // local file fallback

    // Configure pixel buffer output
    NSDictionary* pixelBufferAttributes = @{
        (NSString*)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        (NSString*)kCVPixelBufferMetalCompatibilityKey: @YES
    };
    g_videoOutput = [[AVPlayerItemVideoOutput alloc]
        initWithPixelBufferAttributes:pixelBufferAttributes];

    AVPlayerItem* item = [AVPlayerItem playerItemWithURL:url];
    [item addOutput:g_videoOutput];

    g_player = [AVPlayer playerWithPlayerItem:item];
    [g_player play];
}

void VideoTextureBridge_StopSession(void)
{
    [g_player pause];
    g_player      = nil;
    g_videoOutput = nil;
    if (g_cvMetalTex)  { CFRelease(g_cvMetalTex);  g_cvMetalTex  = nil; }
    g_currentMTLTex = nil;
}

/**
 * Returns the current MTLTexture* as a void* for Unity's UpdateExternalTexture.
 * Call this every frame from VideoTextureReceiver.cs.
 */
void* VideoTextureBridge_GetCurrentTexture(void)
{
    UpdateTexture();
    return (__bridge void*)g_currentMTLTex;
}

#ifdef __cplusplus
}
#endif
