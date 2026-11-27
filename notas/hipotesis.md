# Hipótesis de la revisión estática (antes de medir)

Commit auditado: NimblePros/eShopOnWeb `605beac` (2026-11-20).

Cada hipótesis se confirma o descarta con mediciones. Nada de esto va al informe sin evidencia.

## H1. No hay índice en `Baskets.BuyerId`

- `BasketQueryService.CountTotalBasketItems` filtra `Baskets` por `BuyerId`.
- Lo llama el view component `BasketComponent` del layout: corre en **cada página** que ve un visitante con cookie de carrito, o un usuario logueado.
- `BasketViewModelService.GetOrCreateBasketForUser` también filtra por `BuyerId` (página del carrito, agregar al carrito, checkout).
- El modelo de EF solo indexa `BasketItems.BasketId`, `Catalog.CatalogBrandId`, `Catalog.CatalogTypeId` y `OrderItems.OrderId`.
- Cada visitante anónimo que entra al carrito crea un `Basket`, y nada los limpia. La tabla crece sin límite y cada consulta por `BuyerId` es un recorrido completo.
- **Predicción:** la latencia de todas las páginas crece con el tamaño de `Baskets`, y la CPU de SQL se satura primero.

## H2. No hay índice en `Orders.BuyerId`

- "My orders" filtra `Orders` por `BuyerId`. Es el mismo patrón que H1, con menos tráfico.

## H3. Paginación del catálogo sin `ORDER BY`

- `CatalogFilterPaginatedSpecification` hace `Skip/Take` sin `OrderBy`.
- Las páginas no son deterministas: un producto puede aparecer en dos páginas o en ninguna. Es un problema de **correctitud**, no solo de rendimiento.
- Con OFFSET grande, SQL Server igual recorre todas las filas anteriores.

## H4. La API pública cuenta la tabla completa en cada pedido

- `GET /api/catalog-items` hace `COUNT` y después la página, sin caché (la web sí tiene caché en memoria).
- Probablemente barato con índices, pero hay que medirlo con un catálogo grande.
