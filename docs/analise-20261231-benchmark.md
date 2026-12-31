# Análise das rodadas 0.11.9 — 31/12/2026

Fontes: [session-bench](runs/20261231T192644646Z-8ae2e27a.txt) e [test](runs/20261231T192727660Z-cbcab2fe.txt).

## Resultado

- Testes Rust: 35 aprovados, 0 falhas, 0 ignorados. Código de saída 0.
- CUDA informou 36 camadas e 2.375 MiB de pesos.
- Prefill: 2,654 s na primeira execução e 0,437 s na segunda, redução de 83,5% para o mesmo prompt.
- Primeiro token: 2,655 s e 0,438 s.
- Geração: 2,252 e 2,300 tokens/s após o primeiro token.
- Cache KV: 6 de 7 tokens reutilizados na segunda execução.
- As duas execuções atingiram 16 tokens. Qualidade da resposta não foi avaliada.

## Comparação com o registro manual anterior

O registro anterior mostrou 2,284 e 2,329 tokens/s. A diferença é pequena nestas observações e pode ser variação de execução. Ainda faltam repetições controladas e comparação CPU/CUDA para avaliar desempenho com confiança.

## Próximo marco

Executar generation-compare com 16 passos, examinar top-1 e erro L2 e repetir com prompts variados. Registrar reprovações e limites. Manter operações residentes experimentais até obter equivalência consistente. A comparação com referência externa permanece pendente.

## Rastreabilidade

Os dois registros têm a mesma versão e hash do Cargo.lock. A revisão Git do código estava indisponível no ambiente. O benchmark registra hash do executável. O teste de workspace registra a versão do manifesto e o código de saída.
