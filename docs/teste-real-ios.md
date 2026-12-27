# Teste real — versão 6
Fluxo: iniciar Radar Leitura, manter Uber Driver em primeiro plano; avisos 🟢 PEGAR e 🔴 NÃO PEGAR para cartões completos confirmados em duas leituras OCR. Não é necessário voltar ao Radar entre ofertas.
Avisos mostram valor estimado após combustível, considerando busca + viagem. Não incluem aluguel, Passe, espera ou retorno sem fonte confirmada. Não confirmam ganhos, pagamento, aceite ou conclusão. Não há aceite automático.
Parâmetros existentes são preservados: conferir combustível 0,28/km e meta 40/h usada nos testes. Preferência 25; abaixo disso exige 1,5 vez a meta. Filtro adaptativo pode subir até 25% após 20 ofertas.
A última notificação de oferta substitui a anterior; decisões no app são históricas após 15 s e nunca provam que uma oferta ainda está disponível.
Antes de ficar online, parado: testar banner fora do Radar; verificar Foco, banners e notificações durante compartilhamento da tela. Se teste falhar, não contar com o aviso.
Em uso real verificar: leitura de cartão integral, verde/vermelho corretos, tempo da aparição até banner. OCR local abaixo de 7 s não mede o tempo total nem garante entrega. Não manusear o celular dirigindo; coletar evidências somente parado.
Financeiro completo, Passe e integração das corridas efetivamente concluídas permanecem pendentes.

## V29 — estratégia e semana operacional

- A semana operacional começa segunda-feira às 04:00 no fuso America/Sao_Paulo. Se a transmissão ReplayKit continuar ativa ao cruzar esse limite, a jornada GPS é dividida automaticamente no marco semanal sem encerrar a transmissão.
- O painel de veículo alugado acompanha 80 corridas concluídas e uma meta configurável de 1.200 km GPS por semana. Quilometragem só cobre trechos acompanhados; não comprova elegibilidade oficial da locadora.
- Ofertas abaixo de R$ 25 só podem receber PEGAR quando o retorno líquido por hora atingir 1,5 vez a meta configurada.
- Quando houver pelo menos cinco transições reais em três dias distintos, o Radar estima o intervalo entre chegada ao destino e próxima aceitação, por cidade e faixa de horário. Sem amostra suficiente, não inventa demanda nem adiciona espera aprendida.
- Ainda é obrigatório validar OCR, banners, tempo fim a fim, GPS e a contabilidade no iPhone real, com o veículo parado. Testes automatizados não substituem essa validação.
