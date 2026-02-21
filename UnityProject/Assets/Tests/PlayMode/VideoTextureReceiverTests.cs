using System.Collections;
using NUnit.Framework;
using UnityEngine;
using UnityEngine.TestTools;
using VRBox;
using VRBox.Tests.PlayMode.Mocks;

namespace VRBox.Tests.PlayMode
{
    /// <summary>
    /// Play Mode integration tests for VideoTextureReceiver component.
    /// Verifies that the mock provider's texture is applied to the renderer material.
    /// </summary>
    public class VideoTextureReceiverTests
    {
        private GameObject            _sphere;
        private VideoTextureReceiver  _receiver;
        private MockVideoTextureProvider _mockProvider;
        private Texture2D             _testTexture;

        [SetUp]
        public void SetUp()
        {
            _sphere = GameObject.CreatePrimitive(PrimitiveType.Sphere);

            _mockProvider = _sphere.AddComponent<MockVideoTextureProvider>();

            _testTexture = new Texture2D(64, 32);
            _mockProvider.NextFrame = _testTexture;

            _receiver = _sphere.AddComponent<VideoTextureReceiver>();

            // Inject mock provider via serialized field using reflection
            VideoTextureReceiverTestAccessor.SetProvider(_receiver, _mockProvider);
        }

        [TearDown]
        public void TearDown()
        {
            Object.DestroyImmediate(_sphere);
            Object.DestroyImmediate(_testTexture);
        }

        [UnityTest]
        public IEnumerator Receiver_AppliesMockTexture_ToMaterialMainTex()
        {
            yield return null;  // One frame to call Update

            Texture appliedTex = _sphere.GetComponent<Renderer>().material
                .GetTexture("_MainTex");

            Assert.AreEqual(_testTexture, appliedTex,
                "Receiver should apply mock texture to _MainTex.");
        }

        [UnityTest]
        public IEnumerator Receiver_TextureChanges_UpdatesMaterialNextFrame()
        {
            yield return null;

            Texture2D newTexture = new Texture2D(128, 64);
            _mockProvider.NextFrame = newTexture;

            yield return null;  // Second frame

            Texture appliedTex = _sphere.GetComponent<Renderer>().material
                .GetTexture("_MainTex");

            Assert.AreEqual(newTexture, appliedTex, "Receiver should update to new texture.");
            Object.DestroyImmediate(newTexture);
        }

        [UnityTest]
        public IEnumerator Receiver_NullTexture_DoesNotCrash()
        {
            _mockProvider.NextFrame = null;
            yield return null;
            // Just checking no exception is thrown
            Assert.Pass("No exception with null texture.");
        }
    }

    internal static class VideoTextureReceiverTestAccessor
    {
        public static void SetProvider(VideoTextureReceiver receiver, MonoBehaviour provider)
        {
            var type = typeof(VideoTextureReceiver);
            var flags = System.Reflection.BindingFlags.NonPublic
                      | System.Reflection.BindingFlags.Instance;
            type.GetField("videoProviderOverride", flags)?.SetValue(receiver, provider);
            // Also update the internal _provider field used at runtime
            type.GetField("_provider", flags)?.SetValue(receiver, provider as IVideoTextureProvider);
        }
    }
}
