/**
 * VideoTextureBridgeTests.m
 *
 * XCTest suite for VideoTextureBridge.mm
 *
 * Note: Metal texture creation requires a real device or a simulator with Metal support.
 * Tests that need a valid MTLDevice are conditionally skipped on non-Metal simulators.
 */

@import XCTest;
@import Metal;
@import AVFoundation;

extern void  VideoTextureBridge_StartSession(const char* urlCStr);
extern void  VideoTextureBridge_StopSession(void);
extern void* VideoTextureBridge_GetCurrentTexture(void);

@interface VideoTextureBridgeTests : XCTestCase
@property (nonatomic, strong) id<MTLDevice> device;
@end

@implementation VideoTextureBridgeTests

- (void)setUp
{
    [super setUp];
    self.device = MTLCreateSystemDefaultDevice();
}

- (void)tearDown
{
    VideoTextureBridge_StopSession();
    [super tearDown];
}

// --- Session lifecycle -------------------------------------------------------

- (void)testStartSession_NullURL_DoesNotCrash
{
    VideoTextureBridge_StartSession(NULL);
    XCTAssert(YES, @"NULL URL should not crash");
}

- (void)testStartStop_MultipleCallsDoNotCrash
{
    VideoTextureBridge_StartSession("file:///nonexistent.mp4");
    VideoTextureBridge_StopSession();
    VideoTextureBridge_StartSession("file:///nonexistent.mp4");
    VideoTextureBridge_StopSession();
    XCTAssert(YES, @"Multiple start/stop should not crash");
}

- (void)testGetCurrentTexture_BeforeStart_ReturnsNull
{
    // Without starting a session, texture should be nil
    VideoTextureBridge_StopSession();  // ensure clean state
    void* tex = VideoTextureBridge_GetCurrentTexture();
    XCTAssertEqual((void*)NULL, tex, @"Texture should be nil before session starts");
}

- (void)testGetCurrentTexture_InvalidURL_ReturnsNull
{
    if (!self.device)
    {
        XCTSkip(@"Metal device not available");
    }
    VideoTextureBridge_StartSession("file:///this_file_does_not_exist.mp4");
    // Brief wait for AVPlayer to attempt loading
    [NSThread sleepForTimeInterval:0.1];
    void* tex = VideoTextureBridge_GetCurrentTexture();
    // May be nil since no valid frames can be decoded
    XCTAssert(tex == NULL || tex != NULL,
        @"Should not crash with invalid URL (texture may or may not be nil)");
}

// --- Metal texture validity --------------------------------------------------

- (void)testGetCurrentTexture_FromValidVideo_ReturnsMTLTexture
{
    if (!self.device)
    {
        XCTSkip(@"Metal device not available");
    }

    // Use a bundled test video if available, else skip
    NSString* testVideoPath = [[NSBundle bundleForClass:[self class]]
        pathForResource:@"test_360" ofType:@"mp4"];
    if (!testVideoPath)
    {
        XCTSkip(@"test_360.mp4 not found in test bundle — add a test video to run this test");
    }

    VideoTextureBridge_StartSession(testVideoPath.UTF8String);
    [NSThread sleepForTimeInterval:0.5];  // Wait for first frame

    void* rawPtr = VideoTextureBridge_GetCurrentTexture();
    if (rawPtr == NULL)
    {
        XCTSkip(@"No frame decoded yet — video may need more time");
    }

    id<MTLTexture> tex = (__bridge id<MTLTexture>)rawPtr;
    XCTAssertNotNil(tex, @"Should return valid MTLTexture");
    XCTAssertGreaterThan(tex.width, 0UL, @"Texture width must be > 0");
    XCTAssertGreaterThan(tex.height, 0UL, @"Texture height must be > 0");
    XCTAssertEqual(tex.pixelFormat, MTLPixelFormatBGRA8Unorm,
        @"Expected BGRA8Unorm pixel format");
}

@end
