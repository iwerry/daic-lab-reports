# Auditoria do histórico — 31/12/2026

## Resultado informado no Windows

| Indicador | Valor |
|---|---:|
| Histórico | 17,37 GiB |
| Arquivos | 41.559 |
| Diretórios target identificados | 22 |
| Espaço lógico em target | 17,16 GiB |
| Arquivos em grupos de conteúdo idêntico | 440 |
| Itens ignorados ou erros contabilizados | 0 |

Aproximadamente 98,8% do espaço lógico está em target. O restante é cerca de 0,21 GiB, calculado a partir de valores arredondados.

## Limites da auditoria

O script reconheceu diretórios chamados target com Cargo.toml no diretório pai. Arquivos dentro desses diretórios não passaram pela comparação de duplicados. Fora deles, a comparação SHA-256 cobriu extensões rs, toml, lock, md, zip, cu e ptx, até 100 MiB. A contagem 440 inclui todas as cópias dos grupos, inclusive a primeira. O tamanho recuperável por duplicação ainda não foi calculado.

## Próximo passo

Revisar caches.csv e confirmar que cada target pertence ao histórico e contém apenas artefatos regeneráveis. Preservar código, resultados únicos e quaisquer arquivos próprios dentro de target. Depois da autorização para limpeza, remover apenas os caches revisados e medir novamente o espaço. O projeto ativo e os modelos externos ficam fora da limpeza.

Nenhuma exclusão foi informada nesta etapa.
