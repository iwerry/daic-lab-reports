# Validação no DAIC01 — 31/12/2026

Fonte: saídas de terminal fornecidas para validação do projeto. Resultados de uma execução, sem repetição controlada.

## Ambiente
Windows, GPU3050. Modelo externo Qwen3-4B-Q4_K_M.gguf.

## Resultados
- cargo test --workspace --locked: 35 aprovados, 0 falhas.
- cargo build --release --workspace --locked: concluído em 106 s.
- cuda-check: 2.375 MiB de pesos. Comparação Q e saída com L2 exibido como 0,000000.
- prefill-check, prompt “Explique o que é Rust.”, 7 tokens: serial 2,933 s, lote 8 2,556 s, L2 exibido como 0,00000000. Redução de 12,9% nesta execução.
- prefill-check informou 36 camadas; a lista anterior de cuda-check omite a camada 22. Investigar a diferença antes de afirmar cobertura integral.

## Limites
Os testes não medem qualidade geral nem treinamento. Velocidade de geração e reutilização KV no DAIC01 ainda não foram informadas. Os valores arredondados de L2 não provam igualdade exata.
