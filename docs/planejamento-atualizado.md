# Planejamento revisado do DAIC — 31/12/2026

## Objetivo

Construir um laboratório de IA local em Rust com inferência, chat, pesquisa, ferramentas e experimentos de ajuste. Cada marco deve ter código identificável, testes, métricas e limitações.

## Situação

| Etapa original | Estado |
|---|---|
| Ambiente e convenções | Inventário e organização concluídos no ambiente informado |
| GGUF | Leitura e desquantização implementadas, testes automatizados |
| Runtime | Qwen3 experimental em CPU e CUDA; comparação externa completa ainda precisa de evidência |
| Open Chat | Chat de terminal, streaming, contexto e cache KV experimentais |
| Pesquisa | Planejada |
| Agentes e ferramentas | Planejados |
| Treinamento e LoRA | Planejados |
| Armazenamento | Planejado |
| Imagem e vídeo | Exploração futura |

## Ordem proposta

1. **Fechar a avaliação do runtime.** Medir geração e tempo até o primeiro token em CUDA e CPU com o mesmo modelo e prompt. Registrar repetições, aquecimento e camadas efetivamente carregadas.
2. **Validar caminhos residentes.** Comparar logits, top-1 e tempos em prompts variados. A suíte possui dez casos e comparação de até oito passos por caso. Revisar respostas manualmente. Manter o caminho convencional disponível enquanto houver reprovações.
3. **Conferir referência externa.** Fixar uma versão de referência como llama.cpp e comparar os mesmos tokens e quantização com tolerâncias documentadas. Registrar diferenças e limitações.
4. **Consolidar Open Chat.** Exibir métricas e limites de contexto, testar interrupção e persistência e definir uma interface substituível para o runtime.
5. **Pesquisa e agentes.** Implementar busca e leitura com fontes verificáveis. Depois integrar ferramentas com limites de execução e registros de ações.
6. **Treinamento e armazenamento.** Planejar dados autorizados, divisão de treino e avaliação e experimentos LoRA conforme hardware. Avaliar sincronização com D1/R2 e exportação.
7. **Imagem e vídeo.** Retomar após estabilização da base de texto e definição dos recursos disponíveis.

## Organização

Foram removidos, mediante autorização, 22 diretórios target históricos. O ganho de espaço livre informado foi 15,05 GiB. O tamanho lógico anterior dos targets era 17,16 GiB. A diferença de 2,11 GiB pode refletir alocação em disco ou outras alterações no volume, sem causa confirmada.

## Critérios de acompanhamento

Cada benchmark registra versão, modelo, quantização, hardware, comando, tempos, tokens efetivos, erro numérico e resultado. Melhorias de inferência não alteram os pesos do modelo. Publicar resultados agregados sem caminhos privados ou pesos.
