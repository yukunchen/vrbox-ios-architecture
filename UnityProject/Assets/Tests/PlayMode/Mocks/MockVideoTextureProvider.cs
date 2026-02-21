using UnityEngine;
using VRBox;

namespace VRBox.Tests.PlayMode.Mocks
{
    /// <summary>
    /// Controllable video texture provider for Play Mode integration tests.
    /// Injects a static Texture2D instead of calling the native bridge.
    /// </summary>
    public class MockVideoTextureProvider : MonoBehaviour, IVideoTextureProvider
    {
        /// <summary>The texture to return as the "current video frame".</summary>
        public Texture2D NextFrame;

        /// <inheritdoc/>
        public Texture GetCurrentTexture() => NextFrame;
    }
}
