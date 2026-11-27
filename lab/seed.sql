-- Volumetric seed for the eShopOnWeb load test lab.
-- Run AFTER the app has created and seeded the database (it creates the schema and 12 products).
--
-- Volumes (a shop about a year old where abandoned anonymous baskets are never cleaned up):
--   Catalog      20,000 products
--   Baskets     400,000 baskets (anonymous visitors, GUID buyer ids), 300,000 basket lines
--   Orders      100,000 orders from 20,000 registered buyers, 250,000 order lines
-- Deterministic: same input, same data.
SET NOCOUNT ON;
USE [Microsoft.eShopOnWeb.CatalogDb];

IF (SELECT COUNT(*) FROM Catalog) > 1000
BEGIN
  PRINT 'Already seeded, skipping.';
  RETURN;
END

;WITH n AS (
  SELECT TOP (400000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
  FROM sys.all_objects a CROSS JOIN sys.all_objects b CROSS JOIN sys.all_objects c
)
SELECT i INTO #n FROM n;
CREATE UNIQUE CLUSTERED INDEX ix ON #n(i);

DECLARE @brands INT = (SELECT COUNT(*) FROM CatalogBrands), @types INT = (SELECT COUNT(*) FROM CatalogTypes);
DECLARE @minBrand INT = (SELECT MIN(Id) FROM CatalogBrands), @minType INT = (SELECT MIN(Id) FROM CatalogTypes);

-- Products: ids from 1,000,000 up so they never collide with the HiLo sequence.
INSERT INTO Catalog (Id, Name, Description, Price, PictureUri, CatalogTypeId, CatalogBrandId)
SELECT 1000000 + i,
       CONCAT('Product ', i),
       CONCAT('Description for product ', i),
       CAST(5 + (i * 7919 % 9500) / 100.0 AS decimal(18,2)),
       'http://catalogbaseurltobereplaced/images/products/1.png',
       @minType + (i * 31 % @types),
       @minBrand + (i * 17 % @brands)
FROM #n WHERE i <= 20000;

-- Abandoned anonymous baskets.
INSERT INTO Baskets (BuyerId)
SELECT CONVERT(varchar(36), CAST(HASHBYTES('MD5', CONCAT('basket', i)) AS uniqueidentifier))
FROM #n WHERE i <= 400000;

DECLARE @firstBasket INT = (SELECT MIN(Id) FROM Baskets WHERE BuyerId NOT LIKE '%@%');
INSERT INTO BasketItems (BasketId, CatalogItemId, Quantity, UnitPrice)
SELECT b.Id, 1000000 + 1 + (n.i * 7 % 20000), 1 + n.i % 3, 10.00
FROM #n n JOIN Baskets b ON b.Id = @firstBasket + n.i - 1
WHERE n.i <= 300000;

-- Orders from registered buyers.
INSERT INTO Orders (BuyerId, OrderDate, ShipToAddress_Street, ShipToAddress_City, ShipToAddress_State, ShipToAddress_Country, ShipToAddress_ZipCode)
SELECT CONCAT('buyer', i % 20000, '@example.com'),
       DATEADD(MINUTE, -i * 5, SYSDATETIMEOFFSET()),
       '123 Main St.', 'Kent', 'OH', 'United States', '44240'
FROM #n WHERE i <= 100000;

DECLARE @firstOrder INT = (SELECT MIN(Id) FROM Orders);
INSERT INTO OrderItems (OrderId, UnitPrice, Units, ItemOrdered_CatalogItemId, ItemOrdered_ProductName, ItemOrdered_PictureUri)
SELECT @firstOrder + (n.i % 100000), 10.00, 1 + n.i % 2, 1000000 + 1 + (n.i * 13 % 20000), CONCAT('Product ', 1 + (n.i * 13 % 20000)), 'http://catalogbaseurltobereplaced/images/products/1.png'
FROM #n n WHERE n.i <= 250000;

UPDATE STATISTICS Catalog; UPDATE STATISTICS Baskets; UPDATE STATISTICS BasketItems;
UPDATE STATISTICS Orders; UPDATE STATISTICS OrderItems;

SELECT 'Catalog' t, COUNT(*) c FROM Catalog UNION ALL SELECT 'Baskets', COUNT(*) FROM Baskets
UNION ALL SELECT 'BasketItems', COUNT(*) FROM BasketItems UNION ALL SELECT 'Orders', COUNT(*) FROM Orders
UNION ALL SELECT 'OrderItems', COUNT(*) FROM OrderItems;
