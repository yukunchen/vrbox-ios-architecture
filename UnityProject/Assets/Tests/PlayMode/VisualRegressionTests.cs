using System.Collections;
using System.IO;
using NUnit.Framework;
using UnityEngine;
using UnityEngine.TestTools;

namespace VRBox.Tests.PlayMode
{
    /// <summary>
    /// Visual regression tests: capture screenshots and compare against golden images.
    ///
    /// Golden images live in: Assets/Tests/PlayMode/GoldenImages/
    /// To regenerate them: set REGENERATE_GOLDEN = true and run once.
    ///
    /// Uses pixel-error percentage to tolerate minor anti-aliasing differences.
    /// </summary>
    public class VisualRegressionTests
    {
        private const bool   REGENERATE_GOLDEN = false;
        private const float  MAX_ERROR_PERCENT = 1.0f;   // ≤ 1% of pixels may differ

        private static readonly string GoldenDir = Path.Combine(
            Application.dataPath, "Tests/PlayMode/GoldenImages");

        // --- Helpers ----------------------------------------------------------

        private static IEnumerator CaptureScreenshot(string name, System.Action<Texture2D> callback)
        {
            yield return new WaitForEndOfFrame();
            int w = Screen.width, h = Screen.height;
            var tex = new Texture2D(w, h, TextureFormat.RGB24, false);
            tex.ReadPixels(new Rect(0, 0, w, h), 0, 0);
            tex.Apply();
            callback(tex);
            Object.DestroyImmediate(tex);
        }

        private static float PixelErrorPercent(Texture2D a, Texture2D b, float threshold = 0.02f)
        {
            if (a.width != b.width || a.height != b.height) return 100f;
            Color[] pa = a.GetPixels();
            Color[] pb = b.GetPixels();
            int errors = 0;
            for (int i = 0; i < pa.Length; i++)
            {
                float diff = Mathf.Abs(pa[i].r - pb[i].r)
                           + Mathf.Abs(pa[i].g - pb[i].g)
                           + Mathf.Abs(pa[i].b - pb[i].b);
                if (diff > threshold * 3f) errors++;
            }
            return 100f * errors / pa.Length;
        }

        // --- Test cases -------------------------------------------------------

        [UnityTest]
        public IEnumerator VisualTest_IdentityPose_MatchesGolden()
        {
            string goldenPath = Path.Combine(GoldenDir, "identity_pose.png");
            Texture2D captured = null;

            yield return CaptureScreenshot("identity_pose", tex =>
            {
                captured = new Texture2D(tex.width, tex.height, TextureFormat.RGB24, false);
                Graphics.CopyTexture(tex, captured);
            });

            if (REGENERATE_GOLDEN)
            {
                Directory.CreateDirectory(GoldenDir);
                File.WriteAllBytes(goldenPath, captured.EncodeToPNG());
                Object.DestroyImmediate(captured);
                Assert.Pass($"Golden image written to: {goldenPath}");
                yield break;
            }

            if (!File.Exists(goldenPath))
            {
                Object.DestroyImmediate(captured);
                Assert.Inconclusive($"Golden image not found: {goldenPath}. Run with REGENERATE_GOLDEN=true first.");
                yield break;
            }

            byte[] goldenBytes = File.ReadAllBytes(goldenPath);
            Texture2D golden = new Texture2D(2, 2);
            ImageConversion.LoadImage(golden, goldenBytes);

            float errorPct = PixelErrorPercent(captured, golden);

            Object.DestroyImmediate(captured);
            Object.DestroyImmediate(golden);

            Assert.LessOrEqual(errorPct, MAX_ERROR_PERCENT,
                $"Visual regression: {errorPct:F2}% pixel error exceeds threshold {MAX_ERROR_PERCENT}%");
        }
    }
}
