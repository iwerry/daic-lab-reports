# Organização do DAIC — 31/12/2026

O organizador v1 concluiu a consolidação no Windows. Código ativo, histórico, ferramentas, documentação, relatórios e site ficam sob a pasta do projeto. Os modelos continuam externos.

## Inventário informado antes da movimentação

| Área | Arquivos | Diretórios | MiB |
|---|---:|---:|---:|
| Projeto ativo | 2.646 | 397 | 1.173,50 |
| Histórico | 41.559 | 6.460 | 17.784,28 |
| Setup anterior | 101 | 35 | 24,57 |

Nenhum item foi ignorado no inventário informado. A organização preservou os arquivos. Os tamanhos são os valores reportados pelo script, sem decomposição por tipo de arquivo.

## Estado e próximos passos

- Versão do runtime alinhada pelo organizador a 0.11.9. Revalidar com cargo test --workspace --locked após a alteração.
- Auditar o histórico por versão e tipo de arquivo, identificando fontes únicas, caches target, arquivos compactados e evidências.
- Preservar resultados e código exclusivo antes de considerar remoção de caches.
- Registrar o espaço recuperado apenas após a limpeza e nova medição.

Nenhuma exclusão foi realizada pelo organizador.
