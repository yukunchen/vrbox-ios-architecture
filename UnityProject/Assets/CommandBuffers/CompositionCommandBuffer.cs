using UnityEngine;
using UnityEngine.Rendering;

namespace VRBox
{
    /// <summary>
    /// Composition Layer: alpha-blends the UI render texture over the eye render texture
    /// without applying lens distortion to the UI.
    ///
    /// Setup:
    ///   - Camera A (eye cameras): renders 360° scene → eye RTs
    ///   - Camera B (UI camera):   renders UI Canvas in "Screen Space - Camera" mode → _uiRT
    ///   - This component on Camera A: blends _uiRT on top after everything
    ///
    /// The UI texture is blended AFTER the distortion pass so it remains undistorted
    /// and text stays sharp when viewed through the lens.
    /// </summary>
    [RequireComponent(typeof(Camera))]
    public class CompositionCommandBuffer : MonoBehaviour
    {
        [Tooltip("RenderTexture output from the UI Camera (Camera B).")]
        [SerializeField] private RenderTexture uiRenderTexture;

        [Tooltip("Blend material — should use an alpha-blend Blit shader.")]
        [SerializeField] private Material blendMaterial;

        private Camera        _camera;
        private CommandBuffer _cb;

        private void Awake()
        {
            _camera = GetComponent<Camera>();
        }

        private void OnEnable()
        {
            if (uiRenderTexture == null)
            {
                Debug.LogError("[CompositionCommandBuffer] uiRenderTexture not assigned.");
                return;
            }

            if (blendMaterial == null)
            {
                // Fallback: use Graphics.Blit default (straight copy — no transparency)
                Debug.LogWarning("[CompositionCommandBuffer] blendMaterial not assigned; UI will overdraw without alpha blend.");
            }

            _cb = new CommandBuffer { name = "VR UI Composition Layer" };

            // Blit UI RT on top of the current render target using alpha blend
            if (blendMaterial != null)
                _cb.Blit(uiRenderTexture, BuiltinRenderTextureType.CurrentActive, blendMaterial);
            else
                _cb.Blit(uiRenderTexture, BuiltinRenderTextureType.CurrentActive);

            _camera.AddCommandBuffer(CameraEvent.AfterEverything, _cb);
        }

        private void OnDisable()
        {
            if (_cb != null)
            {
                _camera.RemoveCommandBuffer(CameraEvent.AfterEverything, _cb);
                _cb.Dispose();
                _cb = null;
            }
        }
    }
}
