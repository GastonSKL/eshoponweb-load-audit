SET NOCOUNT ON;
USE [Microsoft.eShopOnWeb.CatalogDb];
DECLARE @b nvarchar(256) = (SELECT TOP 1 BuyerId FROM Baskets ORDER BY Id DESC);
SET STATISTICS IO ON; SET STATISTICS TIME ON;
-- Same shape as BasketQueryService.CountTotalBasketItems (runs on every page for visitors with a basket)
SELECT COALESCE(SUM(i.Quantity), 0) FROM Baskets b JOIN BasketItems i ON i.BasketId = b.Id
WHERE b.BuyerId = @b AND EXISTS (SELECT 1 FROM Catalog c WHERE c.Id = i.CatalogItemId);
SET STATISTICS IO OFF; SET STATISTICS TIME OFF;
SELECT name FROM sys.indexes WHERE object_id IN (OBJECT_ID('Baskets'), OBJECT_ID('Orders')) AND name IS NOT NULL;
