import os
import shutil
import tempfile
import unittest

import helpers as H

try:
    from reportlab.lib.pagesizes import letter
    from reportlab.pdfgen import canvas
    from pypdf import PdfReader  # noqa: F401
    HAVE = True
except ImportError:  # pragma: no cover
    HAVE = False

NORMAL = "The tenant shall pay monthly rent of $1,500 on the first day of every month. Late fees apply after five days."
SPACED = "T h e  t e n a n t  s h a l l  p a y  r e n t  o n  t i m e  e v e r y  m o n t h  a n d  l a t e  f e e s  a p p l y"


def make_pdf(path, pages):
    c = canvas.Canvas(path, pagesize=letter)
    for text in pages:
        if text:
            c.setFont("Helvetica", 10)
            c.drawString(40, 700, text[:110])
        c.showPage()
    c.save()


@unittest.skipUnless(HAVE, "reportlab/pypdf not installed (pip install -r requirements.txt)")
class PdfTests(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.t)
        self.pdf = os.path.join(self.t, "a.pdf")
        self.txt = os.path.join(self.t, "a.txt")

    def run_pdf(self, pages, *extra):
        make_pdf(self.pdf, pages)
        return H.py("pdf_to_text.py", self.pdf, self.txt, *extra)

    def test_normal_pdf_ok(self):
        r = self.run_pdf([NORMAL, NORMAL])
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("[[PAGE 2]]", open(self.txt).read())

    def test_blank_page_stops(self):
        r = self.run_pdf([NORMAL, None])
        self.assertEqual(r.returncode, 2)
        self.assertIn("page(s) 2", r.stdout)
        self.assertTrue(os.path.exists(self.txt))

    def test_all_blank_scanned_like(self):
        self.assertEqual(self.run_pdf([None, None]).returncode, 2)

    def test_spaced_letters_flagged(self):
        r = self.run_pdf([NORMAL, SPACED])
        self.assertEqual(r.returncode, 2)
        self.assertIn("page 2 looks poorly extracted", r.stdout)

    def test_allow_weak(self):
        self.assertEqual(self.run_pdf([NORMAL, None], "--allow-weak").returncode, 0)

    def test_corrupt_pdf_clean_error(self):
        with open(self.pdf, "wb") as f:
            f.write(b"not a pdf at all")
        r = H.py("pdf_to_text.py", self.pdf, self.txt)
        self.assertNotEqual(r.returncode, 0)
        self.assertNotIn("Traceback", r.stderr)

    def test_poor_quality_heuristic(self):
        import pdf_to_text as P
        self.assertIsNone(P.poor_quality(NORMAL))
        self.assertTrue(P.poor_quality(SPACED))
        self.assertTrue(P.poor_quality("rent �� is due on the first day of each month for the term"))
        self.assertTrue(P.poor_quality("#### ///// 1234 ;;;; 5678 ---- ==== 9012 @@@@ ~~~~ 3456 ^^^^ &&&&"))


if __name__ == "__main__":
    unittest.main()
