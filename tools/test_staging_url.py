import unittest
from staging_url import validate


class TestStagingUrl(unittest.TestCase):
    def test_accept(self):
        self.assertEqual(validate("https://staging.example.net/"), "https://staging.example.net")

    def test_reject(self):
        for url in ("", "http://staging.example.net", "https://user:pass@staging.example.net",
                    "https://staging.example.net/path", "https://staging.example.net/?token=secret",
                    "https://staging.example.net/#fragment", "https://staging.example.net:bad",
                    "https://staging.example.net\n", "https://localhost"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                validate(url)


if __name__ == "__main__":
    unittest.main()
