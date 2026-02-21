/**
 * IMUBridge.mm
 *
 * Dual-implementation IMU source:
 *   Phase 1 (development): CMMotionManager — phone built-in sensors
 *   Phase 2 (production):  EAAccessory USB  — external VR box MCU
 *
 * ⚠️  MCU packet format is TBD. The EAAccessory path parses a placeholder
 *     format. Update `parsePacket:` once the MCU protocol is finalised.
 *     Expected fields: quaternion (float x4) + angular velocity (float x3) + timestamp (uint64).
 *
 * C interface (called from Unity via P/Invoke):
 *   void  IMUBridge_Start()
 *   void  IMUBridge_Stop()
 *   void  IMUBridge_GetCurrentQuaternion(float* x, float* y, float* z, float* w)
 *   void  IMUBridge_GetPredictedQuaternion(double dtSec, float* x, float* y, float* z, float* w)
 */

#import <Foundation/Foundation.h>
#import <CoreMotion/CoreMotion.h>
#import <simd/simd.h>

// ---------------------------------------------------------------------------
// Internal state
// ---------------------------------------------------------------------------

static CMMotionManager* g_motionManager   = nil;
static simd_quatf       g_currentQuat     = {0, 0, 0, 1};  // identity
static simd_float3      g_omega           = {0, 0, 0};      // rad/s body frame
static uint64_t         g_lastTimestampNs = 0;
static NSLock*          g_lock            = nil;

// ---------------------------------------------------------------------------
// Pose prediction: q_pred = q ⊗ exp(ω × Δt / 2)
// ---------------------------------------------------------------------------

static simd_quatf QuatExp(simd_float3 halfAngle)
{
    float mag = simd_length(halfAngle);
    if (mag < 1e-9f)
    {
        // Small angle — linear approx, normalise after
        simd_quatf q;
        q.vector = simd_make_float4(halfAngle.x, halfAngle.y, halfAngle.z, 1.0f);
        return simd_normalize(q);
    }
    float sinM = sinf(mag);
    float cosM = cosf(mag);
    simd_quatf q;
    q.vector = simd_make_float4(
        halfAngle.x / mag * sinM,
        halfAngle.y / mag * sinM,
        halfAngle.z / mag * sinM,
        cosM);
    return q;
}

static simd_quatf PredictPose(simd_quatf q, simd_float3 omega, double dtSec)
{
    simd_float3 halfAngle = omega * (float)(dtSec * 0.5);
    simd_quatf dq = QuatExp(halfAngle);
    return simd_normalize(simd_mul(q, dq));
}

// ---------------------------------------------------------------------------
// C Interface
// ---------------------------------------------------------------------------

#ifdef __cplusplus
extern "C" {
#endif

void IMUBridge_Start(void)
{
    if (!g_lock) g_lock = [[NSLock alloc] init];

    // Use CMMotionManager (Phase 1).
    // TODO Phase 2: open EAAccessory session when MCU packet format is finalised.
    if (!g_motionManager)
    {
        g_motionManager = [[CMMotionManager alloc] init];
    }

    if (g_motionManager.deviceMotionAvailable)
    {
        g_motionManager.deviceMotionUpdateInterval = 1.0 / 200.0;  // 200 Hz
        [g_motionManager startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue]
                                             withHandler:^(CMDeviceMotion* motion, NSError* err)
        {
            if (err) return;

            CMQuaternion q = motion.attitude.quaternion;
            CMRotationRate r = motion.rotationRate;

            [g_lock lock];
            // Remap iOS sensor frame → Unity left-hand frame
            g_currentQuat.vector = simd_make_float4(
                -(float)q.x,
                -(float)q.y,
                 (float)q.z,
                 (float)q.w);
            g_omega = simd_make_float3((float)r.x, (float)r.y, (float)r.z);
            [g_lock unlock];
        }];
    }
}

void IMUBridge_Stop(void)
{
    if (g_motionManager.deviceMotionActive)
        [g_motionManager stopDeviceMotionUpdates];
}

void IMUBridge_GetCurrentQuaternion(float* x, float* y, float* z, float* w)
{
    [g_lock lock];
    simd_quatf q = g_currentQuat;
    [g_lock unlock];

    *x = q.vector.x;
    *y = q.vector.y;
    *z = q.vector.z;
    *w = q.vector.w;
}

void IMUBridge_GetPredictedQuaternion(double predictionSeconds,
                                      float* x, float* y, float* z, float* w)
{
    [g_lock lock];
    simd_quatf q     = g_currentQuat;
    simd_float3 omega = g_omega;
    [g_lock unlock];

    simd_quatf predicted = PredictPose(q, omega, predictionSeconds);

    *x = predicted.vector.x;
    *y = predicted.vector.y;
    *z = predicted.vector.z;
    *w = predicted.vector.w;
}

/**
 * Returns the raw current quaternion as a simd_quatf (used by ATWPlugin.mm internally).
 * Not exported to Unity — internal C linkage only.
 */
simd_quatf IMUBridge_GetCurrentQuaternionInternal(void)
{
    [g_lock lock];
    simd_quatf q = g_currentQuat;
    [g_lock unlock];
    return q;
}

#ifdef __cplusplus
}
#endif

// ---------------------------------------------------------------------------
// TODO — Phase 2: EAAccessory USB path
// ---------------------------------------------------------------------------
// When MCU packet format is finalised, implement:
//   1. Open EASession with the VR box protocol string
//   2. Set up NSInputStream delegate
//   3. In -stream:handleEvent:, call parsePacket: to extract:
//      - quaternion  (4 × float32, little-endian)
//      - angular velocity (3 × float32, rad/s)
//      - timestamp   (uint64, nanoseconds since boot)
//   4. Update g_currentQuat and g_omega under g_lock
// ---------------------------------------------------------------------------
