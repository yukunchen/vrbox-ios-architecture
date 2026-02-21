/**
 * IMUBridgeTests.m
 *
 * XCTest suite for IMUBridge.mm
 *
 * These tests run in a standalone Xcode Test Scheme (no Unity required).
 * Add a test target to the Unity-generated Xcode project and include this file.
 *
 * ⚠️  Packet-parsing tests are marked as XCTSkip until the MCU format is finalised.
 */

@import XCTest;
@import CoreMotion;

// Expose the C interface for testing
extern void    IMUBridge_Start(void);
extern void    IMUBridge_Stop(void);
extern void    IMUBridge_GetCurrentQuaternion(float* x, float* y, float* z, float* w);
extern void    IMUBridge_GetPredictedQuaternion(double dt, float* x, float* y, float* z, float* w);

@interface IMUBridgeTests : XCTestCase
@end

@implementation IMUBridgeTests

- (void)setUp
{
    [super setUp];
    IMUBridge_Start();
    // Brief wait for CMMotionManager to initialise
    [NSThread sleepForTimeInterval:0.05];
}

- (void)tearDown
{
    IMUBridge_Stop();
    [super tearDown];
}

// --- Quaternion validity -----------------------------------------------------

- (void)testGetCurrentQuaternion_IsUnitLength
{
    float x, y, z, w;
    IMUBridge_GetCurrentQuaternion(&x, &y, &z, &w);

    float mag = sqrtf(x*x + y*y + z*z + w*w);
    XCTAssertEqualWithAccuracy(1.0f, mag, 1e-3f,
        @"Current quaternion must be unit length, got |q|=%f", mag);
}

- (void)testGetPredictedQuaternion_ZeroDt_MatchesCurrent
{
    float cx, cy, cz, cw;
    IMUBridge_GetCurrentQuaternion(&cx, &cy, &cz, &cw);

    float px, py, pz, pw;
    IMUBridge_GetPredictedQuaternion(0.0, &px, &py, &pz, &pw);

    // Dot product ≈ 1 means same rotation
    float dot = fabsf(cx*px + cy*py + cz*pz + cw*pw);
    XCTAssertEqualWithAccuracy(1.0f, dot, 1e-3f,
        @"Prediction with dt=0 should equal current pose");
}

- (void)testGetPredictedQuaternion_IsUnitLength
{
    float x, y, z, w;
    IMUBridge_GetPredictedQuaternion(0.02, &x, &y, &z, &w);

    float mag = sqrtf(x*x + y*y + z*z + w*w);
    XCTAssertEqualWithAccuracy(1.0f, mag, 1e-3f,
        @"Predicted quaternion must be unit length, got |q|=%f", mag);
}

- (void)testGetPredictedQuaternion_SmallDt_CloseToCurrentPose
{
    float cx, cy, cz, cw;
    IMUBridge_GetCurrentQuaternion(&cx, &cy, &cz, &cw);

    float px, py, pz, pw;
    IMUBridge_GetPredictedQuaternion(0.001, &px, &py, &pz, &pw);

    float dot = fabsf(cx*px + cy*py + cz*pz + cw*pw);
    XCTAssertGreaterThan(dot, 0.999f,
        @"1ms prediction should stay very close to current pose");
}

- (void)testStartStop_MultipleCallsDoNotCrash
{
    // Should be safe to call start/stop multiple times
    IMUBridge_Stop();
    IMUBridge_Start();
    [NSThread sleepForTimeInterval:0.02];
    IMUBridge_Stop();
    IMUBridge_Start();
    XCTAssert(YES, @"Multiple start/stop should not crash");
}

// --- MCU packet parsing (SKIPPED until format finalised) ---------------------

- (void)testPacketParsing_QuaternionFields_SKIPPED
{
    XCTSkip(@"MCU packet format TBD — implement when hardware protocol is finalised");
}

- (void)testPacketParsing_AngularVelocityFields_SKIPPED
{
    XCTSkip(@"MCU packet format TBD — implement when hardware protocol is finalised");
}

- (void)testPacketParsing_TimestampField_SKIPPED
{
    XCTSkip(@"MCU packet format TBD — implement when hardware protocol is finalised");
}

@end
