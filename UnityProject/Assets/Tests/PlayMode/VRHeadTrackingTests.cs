using System.Collections;
using NUnit.Framework;
using UnityEngine;
using UnityEngine.TestTools;
using VRBox;
using VRBox.Tests.PlayMode.Mocks;

namespace VRBox.Tests.PlayMode
{
    /// <summary>
    /// Play Mode integration tests for VRHeadTracking component.
    /// Verifies that predicted pose is applied to the camera rig each frame.
    /// </summary>
    public class VRHeadTrackingTests
    {
        private GameObject       _rig;
        private VRHeadTracking   _headTracking;
        private MockIMUSource    _mockIMU;
        private VRSettings       _settings;

        [SetUp]
        public void SetUp()
        {
            // Build minimal scene
            _rig = new GameObject("VR Rig");

            _mockIMU = _rig.AddComponent<MockIMUSource>();

            _settings = ScriptableObject.CreateInstance<VRSettings>();
            _settings.displayLatencyMs = 4f;

            // VRHeadTracking needs a Camera to call OnPreRender
            _rig.AddComponent<Camera>();

            _headTracking = _rig.AddComponent<VRHeadTracking>();

            // Use SerializedObject reflection to set private fields, OR expose them as internal for tests.
            // Here we use a helper method (see VRHeadTracking test accessor below).
            VRHeadTrackingTestAccessor.SetDependencies(_headTracking, _mockIMU, _settings, _rig.transform);
        }

        [TearDown]
        public void TearDown()
        {
            Object.DestroyImmediate(_rig);
            Object.DestroyImmediate(_settings);
        }

        [UnityTest]
        public IEnumerator HeadTracking_AppliesMockPose_ToRigTransform()
        {
            Quaternion testPose = Quaternion.Euler(15f, 30f, 0f);
            _mockIMU.Pose = testPose;

            yield return null;  // Let one frame process

            // Rotation may differ by prediction delta but should be close
            float dot = Mathf.Abs(Quaternion.Dot(_rig.transform.localRotation, testPose));
            Assert.Greater(dot, 0.99f, "Rig rotation should closely match mock IMU pose.");
        }

        [UnityTest]
        public IEnumerator HeadTracking_RecordsRenderPose_ForATW()
        {
            Quaternion testPose = Quaternion.Euler(10f, 20f, 0f);
            _mockIMU.Pose = testPose;

            yield return null;

            // RenderPose is static, should have been updated
            float dot = Mathf.Abs(Quaternion.Dot(VRHeadTracking.RenderPose, testPose));
            Assert.Greater(dot, 0.99f, "RenderPose should be updated to the predicted pose.");
        }

        [UnityTest]
        public IEnumerator HeadTracking_IdentityPose_LeavesRigAtOrigin()
        {
            _mockIMU.Pose = Quaternion.identity;
            _mockIMU.Omega = Vector3.zero;

            yield return null;

            float dot = Mathf.Abs(Quaternion.Dot(_rig.transform.localRotation, Quaternion.identity));
            Assert.Greater(dot, 0.99f, "Identity pose should keep rig at identity rotation.");
        }
    }

    /// <summary>
    /// Test accessor — exposes private fields of VRHeadTracking for testing.
    /// Implemented with reflection to avoid polluting production code.
    /// </summary>
    internal static class VRHeadTrackingTestAccessor
    {
        public static void SetDependencies(VRHeadTracking headTracking,
            MonoBehaviour imuSource, VRSettings settings, Transform rig)
        {
            var type = typeof(VRHeadTracking);
            var bindingFlags = System.Reflection.BindingFlags.NonPublic
                             | System.Reflection.BindingFlags.Instance;

            type.GetField("imuSourceComponent", bindingFlags)?.SetValue(headTracking, imuSource);
            type.GetField("vrSettings",         bindingFlags)?.SetValue(headTracking, settings);
            type.GetField("cameraRigTransform", bindingFlags)?.SetValue(headTracking, rig);
        }
    }
}
