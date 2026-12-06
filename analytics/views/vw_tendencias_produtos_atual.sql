-- Catálogo da coleta mais recente de cada ambiente, incluindo produtos inativos.
-- Produtos sem dados no Google Trends aparecem como "Sem dados suficientes".
CREATE OR REPLACE VIEW vw_tendencias_produtos_atual AS
WITH ultima AS (
  SELECT env, max(data_coleta) AS data_coleta
  FROM tendencias_produtos_catalogo
  GROUP BY env
)
SELECT
  c.env, c.data_coleta, c.produto_id, c.produto_nome, c.termo_trends, c.produto_ativo, c.preco_venda,
  r.termo_referencia,
  r.popularidade_media, r.popularidade_pico, r.mes_pico, r.fator_sazonalidade,
  r.tipo_feriado_pico, r.evento_associado,
  r.interesse_relativo_referencia_media, r.interesse_relativo_referencia_pico,
  CASE WHEN r.produto_id IS NULL THEN 'Sem dados suficientes' ELSE 'Com dados' END AS situacao
FROM tendencias_produtos_catalogo c
JOIN ultima u ON c.env = u.env AND c.data_coleta = u.data_coleta
LEFT JOIN tendencias_produtos_resumo r
  ON r.env = c.env
  AND r.data_coleta = c.data_coleta
  AND r.produto_id = c.produto_id
