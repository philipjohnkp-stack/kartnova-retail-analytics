# raw_data – read-only zone

These are the files exactly as the source systems exported them. **Do not edit, rename or re-save them.**
If you need a changed copy (for example a CSV export of an `.xlsx`), save it under `outputs/staging_csv/`.

| Folder | Source system | Files | Format |
|---|---|---|---|
| `orders/north/` | North regional OMS | 12 monthly CSVs | comma, CRLF, UTF-8 |
| `orders/south/` | South legacy ERP | 12 monthly CSVs | comma, CRLF, UTF-8 **with BOM**, different headers |
| `orders/east/` | East OMS (Linux) | 12 monthly CSVs | **semicolon**, LF, UTF-8 |
| `orders/west/` | West regional OMS | 12 monthly CSVs | comma, CRLF, UTF-8 |
| `customers/` | CRM full export (02 Jan 2026) | 1 `.xlsx` | title rows above the header |
| `customers/delta/` | CRM changes Jan–Mar 2026 | 1 CSV | comma, CRLF, UTF-8 |
| `products/` | Product information system | 1 `.xlsx` | merged title row |
| `returns/` | Warehouse management system | 1 `.txt` | **pipe `|`**, LF, UTF-8 |
| `reference/` | Store master + Finance targets | 1 CSV + 1 `.xlsx` | targets are **wide** (one column per month) |

See `docs/02_Data_Dictionary.md` for every column.
