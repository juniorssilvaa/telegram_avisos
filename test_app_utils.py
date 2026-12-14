import unittest

from app import extract_name_from_sgp, extract_phone_from_sgp, normalize_phone_br


class UtilsTest(unittest.TestCase):
    def test_normalize_phone(self):
        self.assertEqual(normalize_phone_br("(94) 99999-9999"), "+5594999999999")
        self.assertEqual(normalize_phone_br("5594999999999"), "+5594999999999")
        self.assertIsNone(normalize_phone_br("9999-9999"))

    def test_extract_phone_and_name(self):
        data = {
            "cliente": {
                "nome": "Maria Silva",
                "contatos": [
                    {"telefone_fixo": "(94) 3333-3333"},
                    {"whatsapp": "(94) 98888-7777"},
                ],
            }
        }
        self.assertEqual(extract_phone_from_sgp(data), "+5594988887777")
        self.assertEqual(extract_name_from_sgp(data), "Maria Silva")


if __name__ == "__main__":
    unittest.main()
