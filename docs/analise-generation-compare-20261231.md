# Comparação CUDA residente — 31/12/2026

Fonte: [rodada generation-compare](runs/20261231T193037303Z-38cb3f7f.txt), runtime 0.11.9, Qwen3-4B-Q4_K_M, prompt de 7 tokens e 16 passos. O processo terminou com código 1.

| Métrica | Convencional | Residente |
|---|---:|---:|
| Prefill | 2,627 s | 2,374 s |
| Decode | 6,544 s | 5,702 s |
| Decode tokens/s | 2,292 | 2,631 |

A velocidade observada aumentou 14,8%. A medição ocorreu em sequência e pode sofrer efeito de aquecimento. Uma execução não estabelece ganho geral.

## Precisão

Top-1 coincidiu em 16/16 passos. O maior erro L2 relativo foi 0,06374632, acima do limite 0,01 por um fator de 6,37. A comparação foi reprovada. O teste força os tokens da referência nos dois caminhos, portanto a coincidência observada tem alcance limitado.

Erros por passo informados no terminal:

```text
0  0.05744063
1  0.02372773
2  0.03734883
3  0.02982091
4  0.02474803
5  0.02944037
6  0.02436338
7  0.05288918
8  0.02732173
9  0.03538457
10 0.03511697
11 0.02799677
12 0.03065327
13 0.06374632
14 0.02509175
15 0.03696998
```

Foram informadas 576 chamadas de atenção residente e 576 de FFN residente.

## Diagnóstico seguinte

Verificar atenção e FFN isoladamente, começando por uma camada e expandindo a cobertura. Se os testes isolados passarem, investigar o acúmulo de diferenças no decoder completo e o cache KV. Manter o caminho residente experimental até cumprir a tolerância em sequências variadas.
