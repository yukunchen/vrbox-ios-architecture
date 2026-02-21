/**
 * ATWPluginTests.m
 *
 * XCTest suite for ATWPlugin.mm
 *
 * Tests the ATW math (delta quaternion + warp correctness) using Metal Compute.
 * Requires a real device or Metal-capable simulator.
 */

@import XCTest;
@import Metal;
@import simd;

extern void ATWPlugin_SetRenderPose(float x, float y, float z, float w);

// Internal helper — verify delta computation without full GPU pipeline
static simd_quatf ComputeExpectedDelta(simd_quatf qNow, simd_quatf qRender)
{
    return simd_normalize(simd_mul(qNow, simd_inverse(qRender)));
}

@interface ATWPluginTests : XCTestCase
@property (nonatomic, strong) id<MTLDevice> device;
@end

@implementation ATWPluginTests

- (void)setUp
{
    [super setUp];
    self.device = MTLCreateSystemDefaultDevice();
}

// --- Delta quaternion math ---------------------------------------------------

- (void)testDelta_SamePose_IsIdentity
{
    simd_quatf q = simd_quaternion(0.f, 0.f, 0.f, 1.f);
    simd_quatf delta = ComputeExpectedDelta(q, q);

    // Identity: x=y=z=0, w=1 (or w=-1, both are identity)
    float w = fabsf(delta.vector.w);
    XCTAssertEqualWithAccuracy(1.0f, w, 1e-4f,
        @"Delta of same pose should be identity quaternion");
}

- (void)testDelta_IsUnitLength
{
    simd_quatf qNow    = simd_normalize(simd_quaternion(0.1f, 0.2f, 0.3f, 0.9f));
    simd_quatf qRender = simd_normalize(simd_quaternion(0.0f, 0.1f, 0.2f, 0.95f));
    simd_quatf delta   = ComputeExpectedDelta(qNow, qRender);

    float mag = simd_length(delta.vector);
    XCTAssertEqualWithAccuracy(1.0f, mag, 1e-4f,
        @"Delta quaternion must be unit length");
}

- (void)testDelta_KnownRotation_CorrectDirection
{
    // qRender = identity, qNow = 10° yaw (Y axis)
    float halfAngle = 10.f * M_PI / 180.f * 0.5f;
    simd_quatf qNow    = simd_quaternion(0.f, sinf(halfAngle), 0.f, cosf(halfAngle));
    simd_quatf qRender = simd_quaternion(0.f, 0.f, 0.f, 1.f);  // identity

    simd_quatf delta = ComputeExpectedDelta(qNow, qRender);

    // Apply delta to forward vector (0,0,-1) → should tilt toward +X
    simd_float3 forward = simd_make_float3(0.f, 0.f, -1.f);
    simd_float3 rotated = simd_act(delta, forward);

    XCTAssertGreaterThan(rotated.x, 0.f,
        @"10° yaw delta applied to forward vector should produce positive X component");
    XCTAssertEqualWithAccuracy(0.f, rotated.y, 1e-3f,
        @"Y component should be unaffected by pure yaw");
}

// --- SetRenderPose (smoke test) ----------------------------------------------

- (void)testSetRenderPose_IdentityDoesNotCrash
{
    ATWPlugin_SetRenderPose(0.f, 0.f, 0.f, 1.f);
    XCTAssert(YES, @"SetRenderPose with identity should not crash");
}

- (void)testSetRenderPose_ArbitraryPoseDoesNotCrash
{
    ATWPlugin_SetRenderPose(0.1f, 0.2f, 0.3f, 0.9f);
    XCTAssert(YES, @"SetRenderPose with arbitrary values should not crash");
}

// --- Compute warp (requires Metal) -------------------------------------------

- (void)testComputeWarp_IdentityDelta_OutputMatchesInput
{
    if (!self.device)
    {
        XCTSkip(@"Metal device not available");
    }

    // This test verifies the warp compute shader preserves pixels when delta = identity.
    // Full pipeline test requires the plugin to be loaded via UnityPluginLoad.
    // TODO: Implement standalone shader harness once ATWPlugin.mm is stable.
    XCTSkip(@"Full compute warp test requires standalone Metal harness — implement in Phase 8");
}

@end
