using UnityEngine;
using UnityEngine.Rendering;

namespace VRBox
{
    /// <summary>
    /// Inserts a lens distortion pass into the Built-in render pipeline
    /// using a CommandBuffer on CameraEvent.BeforeImageEffects.
    ///
    /// Each eye camera should have this component attached.
    /// The Brown distortion parameters (K1/K2) are read from VRSettings.
    /// </summary>
    [RequireComponent(typeof(Camera))]
    public class DistortionCommandBuffer : MonoBehaviour
    {
        [SerializeField] private VRSettings vrSettings;
        [SerializeField] private Shader distortionShader;

        private Camera         _camera;
        private CommandBuffer  _cb;
        private Material       _distortionMat;
        private RenderTexture  _distortedRT;

        private static readonly int K1Prop = Shader.PropertyToID("_K1");
        private static readonly int K2Prop = Shader.PropertyToID("_K2");

        private void Awake()
        {
            _camera = GetComponent<Camera>();
        }

        private void OnEnable()
        {
            if (distortionShader == null)
            {
                Debug.LogError("[DistortionCommandBuffer] distortionShader not assigned.");
                return;
            }

            _distortionMat = new Material(distortionShader) { hideFlags = HideFlags.HideAndDontSave };
            UpdateDistortionParams();

            // Create intermediate RT at screen resolution
            _distortedRT = new RenderTexture(
                Screen.width / 2, Screen.height,  // half width per eye
                0, RenderTextureFormat.Default);
            _distortedRT.Create();

            _cb = new CommandBuffer { name = "VR Lens Distortion" };
            _cb.Blit(BuiltinRenderTextureType.CurrentActive, _distortedRT, _distortionMat);
            _cb.Blit(_distortedRT, BuiltinRenderTextureType.CurrentActive);

            _camera.AddCommandBuffer(CameraEvent.BeforeImageEffects, _cb);
        }

        private void OnDisable()
        {
            if (_cb != null)
            {
                _camera.RemoveCommandBuffer(CameraEvent.BeforeImageEffects, _cb);
                _cb.Dispose();
                _cb = null;
            }

            if (_distortedRT != null)
            {
                _distortedRT.Release();
                _distortedRT = null;
            }

            if (_distortionMat != null)
            {
                DestroyImmediate(_distortionMat);
                _distortionMat = null;
            }
        }

        private void OnValidate()
        {
            UpdateDistortionParams();
        }

        private void UpdateDistortionParams()
        {
            if (_distortionMat == null || vrSettings == null) return;
            _distortionMat.SetFloat(K1Prop, vrSettings.k1);
            _distortionMat.SetFloat(K2Prop, vrSettings.k2);
        }
    }
}
