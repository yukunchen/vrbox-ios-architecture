using UnityEngine;
using VRBox;

namespace VRBox.Tests.PlayMode.Mocks
{
    /// <summary>
    /// Controllable IMU source for Play Mode integration tests.
    /// Inject into any component that accepts IIMUSource.
    /// </summary>
    public class MockIMUSource : MonoBehaviour, IIMUSource
    {
        /// <summary>Override to simulate specific head orientations.</summary>
        public Quaternion Pose  = Quaternion.identity;

        /// <summary>Override to simulate specific angular velocities (rad/s).</summary>
        public Vector3 Omega = Vector3.zero;

        /// <inheritdoc/>
        public Quaternion GetCurrentPose() => Pose;

        /// <inheritdoc/>
        public Quaternion GetPredictedPose(float predictionSeconds) =>
            PosePrediction.Predict(Pose, Omega, predictionSeconds);
    }
}
