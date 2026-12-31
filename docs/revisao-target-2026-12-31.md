# Revisão dos targets históricos — 31/12/2026

A listagem informada contém 22 diretórios target associados a versões antigas.

| Grupo | Espaço lógico aproximado |
|---|---:|
| 16 maiores targets | 17.337,09 MiB (16,93 GiB) |
| 6 menores targets | 235,27 MiB (0,23 GiB) |
| Total listado | 17.572,36 MiB (17,16 GiB) |

Os maiores targets têm entre 793,39 e 1.159,25 MiB. O total é a soma de valores arredondados da listagem. A auditoria inicial mediu 17,37 GiB no histórico inteiro.

## Decisão

Candidatos à remoção são os caches de compilação do histórico. Antes de excluir, verificar os marcadores Cargo, fontes de cada versão e arquivos próprios dentro de target. Preservar executáveis ou resultados únicos necessários para reprodução. A pasta current e os modelos externos ficam fora do escopo.

A redução potencial é de até cerca de 17,16 GiB de espaço lógico, sujeita à revisão e à medição posterior de espaço em disco. Nenhuma exclusão foi informada.
