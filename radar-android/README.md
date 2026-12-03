# Radar Inteligente Android V1 — experimental
Projeto separado do iOS. Logo oficial reutilizada byte por byte.
- Android 8+ (API 26), alvo 35. Captura autorizada MediaProjection com serviço visível; prefira compartilhar somente o aplicativo do motorista em Android 14+.
- OCR latino ML Kit incorporado; sem armazenamento de imagens, texto bruto ou endereços. Somente análise de ofertas e valores reconhecidos. Sem aceite automático.
- Regras iniciais de rentabilidade após combustível e meta semanal planejada portadas do iOS; duas leituras consistentes antes de recomendar PEGAR. Sem garantia de 7 segundos até teste real.
- Uber, 99, inDrive: leitura conservadora com identificação explícita; layouts reais ainda não validados.
- Financeiro V1: leitura conservadora de saldo e campos semanais explícitos da Uber, abastecimento acumulado na semana, não conciliação de viagens. Ainda não inclui reconhecimento automático de pagamentos/conclusões, saldo Zarp reconciliado, histórico adaptativo, GPS, passe observado ou Street View.
- APK debug assinado para teste, não para publicação. Não use dados de terceiros; autorização do dono do aparelho, conta própria e testes estacionado.
- CI: GitHub Actions / Build Radar Android V1. O artefato é gerado apenas após testes e compilação aprovados.
- Local: JDK 17, Android SDK 35, Gradle 8.9: gradle testDebugUnitTest assembleDebug.
