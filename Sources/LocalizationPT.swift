/// Перевод интерфейса на португальский. Строка номер N соответствует ключу номер N в `buroKeys`.
let translationsPT: [String:String] = buroTranslations(#"""
É necessária confirmação
Solicitações: %d
O modo da execução atual é «%@».
O modo «%@» passa a valer na próxima execução. Ao parar, a tarefa volta ao rascunho.
Recusar
Permitir até o fim da execução
Permitir uma vez
Sob solicitação
Confirmar por mim
Bloquear solicitações
Somente leitura
Pasta de trabalho
Gravação paralela por arquivos
Acesso total
Escolha um arquivo de agente .
. Arquivos com a antiga extensão .buroagent também são lidos.
Abrir
O arquivo contém todas as configurações do agente, inclusive suas orientações e os textos dos prompts. Compartilhe apenas com quem você confia.
Exportar
Importar agente
O agente entra no catálogo e no projeto «%@». Nenhuma execução é iniciada.
Cancelar
Adicionar agente
Responsável
Nome do responsável
Área
Por exemplo, desenvolvimento
Cor do perfil
Cor do bloco #%06X
 · Arquivo da versão 
Trabalho do Codex e do Claude
Mecanismo padrão
O arquivo não define o modo: aplica-se «%@».
Máximo de rodadas: %d
Responsável no modo com revisor: 
Modelos e confirmações
Esforço: 
Automático
modelo não verificado
Confirmações: 
 · no arquivo «%@»
Aceitar «%@» do arquivo
Sem essa escolha, a confirmação automática é substituída por «%@». O bloqueio de solicitações é transferido como está.
Substituições feitas ao ler o arquivo
Orientações e prompts
Os textos aparecem literalmente; variáveis como {{history}} não são substituídas.
próprio
padrão
O modelo define a tarefa que a CLI recebe. Leia-o por completo.
Perfil: suporte
Perfil: desenvolvimento
Perfil: marketing
Perfil: próprio
O limite de %@ foi esgotado.
Não foi possível abrir a imagem
Agente
O arquivo não pode ser lido: espera-se um objeto JSON no formato «%@».
O arquivo não tem o campo format.
O arquivo tem outro formato: format = «%@», é necessário «%@».
O arquivo não tem o campo version.
A versão de formato %d não é compatível: o aplicativo lê a versão %d.
O arquivo não tem o objeto agent.
O campo agent.name é obrigatório e não pode ficar vazio.
O campo agent.agent é obrigatório e não pode ficar vazio.
O campo agent.kind é obrigatório.
Valor inválido em agent.kind: «%@». Disponíveis: 
O campo agent.prompts.%@ deve ser uma string.
A chave prompts.rules foi ignorada: as orientações do agente vêm no campo rules.
A chave de prompt «%@» foi ignorada: o aplicativo não a conhece.
O retrato «%@» é desconhecido: o estilo pelo tipo de papel foi mantido.
O campo agent.tileRGB está fora da faixa 0…16777215: %d.
Mecanismo inválido em agent.modelDefaults: «%@». Disponíveis: 
O campo agent.modelDefaults.%@ deve ser um objeto.
O campo agent.modelDefaults.%@.model não pode ficar vazio.
Valor inválido em agent.modelDefaults.%@.effort: «%@».
Valor inválido em agent.team: «%@». Disponíveis: 
O campo agent.rounds está fora da faixa %d…%d: %d.
Mecanismo inválido em agent.approvalPolicies: «%@». Disponíveis: 
Valor inválido em agent.approvalPolicies.%@. Disponíveis: 
Confirmações de %@: «%@» no arquivo → «%@».
O campo agent.%@ foi ignorado: o aplicativo não o conhece.
O arquivo do agente passa de %d KiB (%d bytes) e não é lido.
O campo %@ deve ser uma string.
Valor inválido em %@: «%@». Disponíveis: 
O campo %@ deve ser um número inteiro.
O campo %@ deve ser um objeto.
O modelo %@ «%@» não foi verificado: o catálogo de modelos está indisponível.
O modelo %@ «%@» está indisponível: foi escolhido «Padrão da CLI».
O esforço %@ «%@» está indisponível para o modelo escolhido: redefinido para «Automático».
Instale a CLI do %@ e repita a execução.
É necessário entrar com o ChatGPT. Abra o Terminal e execute codex login.
É necessário entrar com a assinatura do Claude. Abra o Terminal e execute claude auth login.
O limite do Claude Code foi esgotado.
O Claude Code terminou com erro.
Ferramenta · 
Preparando o resultado
Sessão do Claude Code aberta
O Codex terminou com erro.
Executando um comando
Alterando arquivos
Trabalhando na tarefa
Sessão do Codex aberta
O Claude Code não ativou «Confirmar por mim». Verifique se o Auto está disponível para o modelo e a conta escolhidos.
O Claude Code não confirmou o modo automático.
O Claude Code pediu novo login. Toque em «Entrar no Claude Code» no menu do quadro ou no cartão e repita a tarefa.
%@ terminou sem resultado (código %d).
Documento
Imagem
Encerrar as execuções ativas?
Ainda há responsáveis trabalhando no AI - Command Center.
Continuar trabalhando
Parar e sair
Nova tarefa
Adicionar projeto…
Coordenador…
Histórico de versões
Você
Eu
Escreva a primeira instrução desta tarefa.
Para as mensagens mais recentes
Enunciado
Trabalho com o agente
Revisor
Como o agente
Adicione ao projeto um agente para quem a tarefa possa ser transferida.
Título da tarefa
Salvar
Renomear
Transferir
Etapa
Abrir no Finder
Etapa da tarefa
Tarefas relacionadas · 
Seção do cartão
Marcar como visto
Ler em voz alta / parar
Para a base de conhecimento
O resultado do responsável aparecerá aqui.
Ainda não houve execuções.
Tempo dedicado a este registro
Texto da solicitação
O agente aguarda resposta à pergunta no chat
Modelo
Modelos
Configurações da execução
Responsável de reserva
Quando as avaliações empatam ou não há dados dos dois serviços.
Responsável pela tarefa
Modo de execução
Máximo de rodadas: 
Anexando arquivos…
Entrar no Claude Code
Parar
Iniciar a tarefa
Executar a tarefa
Analisar a tarefa
Responder
Enviar
Para a fila de mensagens desta tarefa
Enviar a instrução
Orientação para a área «%@»
Aprovar
Deixe a regra e as condições em que ela pode valer para outras tarefas.
Acesso · 
Acesso
A pasta de trabalho inicia o responsável assim que a pasta fica livre. A gravação paralela planeja primeiro os arquivos específicos. O acesso total permite comandos com os direitos do usuário atual.
Confirmações da próxima execução
Confirmações
Como o agente · 
Política de confirmações para a próxima execução manual neste chat.
Será salva para uma execução manual de um único responsável, a escolha automática ou a execução antes da revisão.
O agente não devolveu um escopo pronto nem uma pergunta sobre ele. Você pode repetir a instrução.
Não foi possível salvar a transferência.
Escolha outro agente do projeto e indique a instrução.
Aguarde o fim da execução atual no cartão.
De 
Transferir a tarefa
Para quem
Escolha um agente
Instrução
Transferir e iniciar
Sem reforço
Mínimo
Baixo
Médio
Alto
Muito alto
Máximo
Ultra
Padrão da CLI
Reforço
Ultra · com delegação
Nível de raciocínio para %@
Reforço de %@
Padrão
Outro modelo…
Modelo para %@
Modelo do %@
Identificador do modelo
Aplicar
Digite o identificador de um modelo disponível na sua CLI.
Sessão
Semana
Reinício 
Não foi possível abrir o canal de comunicação com o agente.
O App Server recusou a solicitação do Codex.
O App Server não abriu a sessão do Codex.
O Codex não aplicou o modo de confirmações escolhido. Verifique as restrições nas configurações do Codex.
O Codex não confirmou os limites exatos de gravação antes de começar.
O Codex não aplicou o nível de acesso escolhido. Verifique as restrições nas configurações do Codex.
A sessão do Codex foi interrompida antes da resposta.
O agente devolveu uma resposta vazia.
Pasta  
Acesso à rede
Entrada no terminal
Execução de comando
Alteração de arquivos
Pasta solicitada para gravação  
Direitos adicionais
O App Server encerrou antes da resposta.
Não foi possível conectar o microfone de entrada. Verifique as configurações de som do macOS.
O registro não tem um link válido para o chat do Codex
O histórico de execuções do Codex está temporariamente indisponível
O histórico do Codex não tem registro desta execução
O Codex não confirmou o fim da execução
O histórico do Codex não contém um horário de término válido
Coordenador
Verificação %@
Verificar de novo
Fechar
Projeto
Todos os projetos
Seção
Tarefas atuais
Registro de liberações
Parar a execução?
«%@». A instrução será salva no rascunho e a gravação será liberada depois que o processo parar.
Verificando execuções e atribuições…
Não há execuções nem bloqueios
Aguardam início
Em andamento
Aguardam resposta
Processos de execuções anteriores
Grupo de processos %d
Aguarda-se o fim do processo que ainda mantém a gravação.
Status não confirmado
O cartão está na fila sem execução planejada
Parando…
Remover da fila
Parar…
Hora de início
Tempo de espera
Ativo
Pode ser liberado
Gravação no Finder
Remover a atribuição
Verificado %@
Recursos de gravação (%d)
Ainda não há atribuições liberadas
Retomado %@
Aguardam gravação · 
As tarefas estão em execução
Há resultados não vistos
Tarefas internas · 
Triagem de tíquetes · 
 · nº 
Em revisão
Quadro de tarefas
Adicionar projeto
Escolha uma tarefa no quadro
A conversa dela abrirá aqui.
O agente foi adicionado ao projeto «%@».
Entendi
Estatísticas
Estatísticas do projeto
PROJETOS
Escolher projeto
NO PROJETO
Todas as tarefas
AGENTES
Ainda não há agentes
Pasta do projeto
No projeto atual
Arraste para o quadro do projeto atual
Configurações do agente…
Adicionar ao projeto atual
Exportar…
Pasta do projeto no Finder
Projetos e filtros do quadro
Agentes: %d   /   Tarefas: %d
Aguardam resposta %d
Configurações…
Fundo do projeto…
Mostrar a coluna «Pronto»
Recolher as colunas sem tarefas
Novo espaço de trabalho
Importar agente…
Adicionar do catálogo
Acesso pelo telefone…
Entrar no Claude Code…
Cartões do registro lidos: %d
Importar um agente
Importar um agente de um arquivo .
Limpar o filtro
Encontrar uma tarefa
Importação
Aguardam triagem: %d
Remover os que aguardam
Lendo a exportação…
Aguardam resposta · %d
Não há tarefas marcadas
Tarefas marcadas
Etapa de trabalho do agente no AI - Command Center
Recolher a coluna «%@»
, tarefas: %d
, resultados não vistos: %d
. Recolher a coluna
Adicionar tarefa
Não há tarefas
. Expandir a coluna
. A coluna está recolhida. Expandir
As configurações do agente «%@ · %@» foram exportadas para um arquivo.
Não foi possível exportar o agente. 
O arquivo do agente não foi lido. 
%@ · Tíquetes lidos: %d
 · Fora da fila de resposta: %d
. Ignorados: %d. %@
Indique a grafia correta do termo.
«%@» já está ligado à grafia «%@».
O dicionário já tem %d entradas. Exclua uma para adicionar outra.
Arquivo não encontrado
Abrir «
» na visualização
Abrir 
Abrir na visualização
Mostrar no Finder
Abrir em um aplicativo
Copiar o caminho
Remover 
Não foi possível aceitar o arquivo.
Arraste um arquivo do Finder.
Não foi possível ler a imagem arrastada.
Não foi possível ler o anexo.
Arraste arquivos ou cole no texto com ⌘V
Escolher arquivos…
Documentos
Abrir a visualização
Folhear todos os documentos da tarefa em uma janela separada
Ainda não há documentos.
 de 
 (⌥ com a seta)
Documento anterior
Documento seguinte
Tamanho real
Ajustar à janela
Não foi possível mostrar «%@».
O arquivo «%@» não foi encontrado.
Abra-o em um aplicativo com o botão no canto superior direito.
Escolha um arquivo: 
O agente já foi excluído.
Cartão não encontrado.
Não foi possível salvar o cartão.
Novo projeto
Adicionar
Escolher a pasta do projeto…
Nome do projeto
Configurações do agente
Avatar
Por exemplo, suporte
Perfil
Suporte
Desenvolvimento
Marketing
Próprio
Cor do bloco
Confirmações padrão para os chats
Modelos padrão
Faz o trabalho
Escreve a revisão
Assim que as conclusões coincidirem, a resposta final aparece no cartão.
Conhecimento e orientações do proprietário
Os dois responsáveis recebem estas orientações ao iniciar uma tarefa desta área.
Tarefa
Nome da tarefa
Remover da tarefa
Salvando…
Criar a tarefa
Criar e iniciar
Criar a tarefa e entregá-la já ao responsável
Importar
Link para a exportação de um tíquete ou lista
Escolher um arquivo JSON…
Analisar conforme as configurações do agente
Cada tíquete aparecerá no quadro como um cartão próprio. Uma nova importação atualiza a conversa.
O ditado no idioma escolhido está indisponível no macOS agora.
Permita o reconhecimento de fala para o AI - Command Center nas configurações do sistema.
Escolha um microfone de entrada nas configurações de som do macOS.
Resta %@
Copiar para a área de transferência
Copiado
Mensagem sobre a tarefa
Enunciado da tarefa
A porta %d está indisponível.
O espaço de trabalho ainda não foi aberto.
A porta %d está sendo liberada…
A porta %d está ocupada ou fechada. 
Acesso pelo telefone
Forma de conexão
Pela internet
Por Wi-Fi
Pronto
Abrir o quadro para o telefone
QR code com o link para o telefone
Link para o telefone
Copiar
Verificar no Mac
Trocar o código de acesso
Os telefones anteriores precisarão de um novo link.
O Mac não está conectado ao Wi-Fi nem ao Ethernet. O telefone precisa de um endereço na mesma rede.
Porta
Como instalar no Android
O link funciona apenas na rede doméstica e somente com este código. Dentro da rede a troca não é criptografada, então não abra a porta para a internet.
Conecte o Mac e o telefone à mesma rede Wi-Fi.
Aponte a câmera do telefone para o QR code e abra o link no Chrome.
No Chrome toque em «⋮» e escolha «Adicionar à tela de início» — aparecerá o ícone «AI - Command Center».
Abra as tarefas pelo ícone: o código de acesso fica salvo no navegador e não é preciso escanear de novo.
Cole o código de registro de uso único do Mac a partir do console do servidor.
Código de uso único
Registrar o Mac
Acesso pela internet
O Mac está online
Conectando ao servidor…
Desconectado
Encerrar o acesso deste telefone?
Encerrar o acesso
Conectar Android
QR code de conexão do Android
Abra o leitor de QR no aplicativo Android. Compare a impressão no telefone e no Mac e confirme o telefone.
Copiar o link
Conectado
É preciso conectar de novo
Aguarda confirmação
A impressão coincide
Revogar
atribuição
A atribuição pertence a outra instância ou a outro computador
O processo do AI - Command Center está ativo · PID %d
Não foi possível verificar o processo · PID %d
Um processo da execução anterior continua trabalhando
O processo do AI - Command Center e suas execuções anteriores terminaram
Uma atribuição externa precisa da confirmação do proprietário. O registro não indica a execução
O registro não indica o chat do responsável
O Codex confirma uma execução ativa
O histórico não confirma o fim da execução indicada no registro
O lançamento do registro é mais recente que a execução concluída no Codex
terminou
foi interrompida ou terminou com erro
O histórico do Codex confirmou que a execução %@
Forte
Médio
Suave
Imagem pessoal
Fundo padrão
Ardósia
Meia-noite
Grafite
Pinheiro
Índigo
Basalto
Carvão
Mar
Fumaça
Ameixa
Névoa
Gelo
Papel
Pérola
Menta
Céu
Seixo
Pó
Prata
Linho
Areia
Trigo
Café
Caramelo
Argila
Pergaminho
Terracota
Kraft
Palha
Cacau
Não foi possível abrir este arquivo como imagem.
Não foi possível salvar o fundo do projeto.
Um fundo próprio do quadro ajuda a ver de imediato em qual projeto o trabalho acontece. As variantes prontas estão agrupadas por tema de aparência, e a imagem pessoal pode ser qualquer arquivo.
Escolher imagem…
Substituir a imagem…
Redefinir o fundo
Saturação
Primeiro adicione um projeto.
Fundo do projeto
Cada projeto tem o seu fundo de quadro: uma variante pronta para o tema de aparência ou uma imagem pessoal.
Configurar o fundo…
Preencha a seção «
».
Para transferir uma tarefa, mantenha {{command}} no modelo e {{previous}} na transferência da resposta e da revisão.
Erro ao salvar
Editor de prompts
Visualização
Edição
Solicitação por cartão
Há alterações não salvas
Salvo
Salvar os prompts
Fechar o editor e descartar as alterações não salvas?
Descartar e fechar
Continuar editando
Campos do cartão: {{project}}, {{area}}, {{agent}}, {{rules}}, {{mode}}, {{reference}}, {{title}}, {{detail}}, {{history}}, {{command}}, {{documents}}
Campos da transferência: {{engine}}, {{author}}, {{previous}}, {{round}}, {{limit}}
Formato de resposta da CLI
Restaurar o texto do perfil
Conversar com o Codex
Você pode perguntar como a orientação funciona ou pedir para mudá-la.
Redação sugerida
Para o editor
O Codex está preparando a resposta
Parar
Pergunta ou correção
Pergunta ou correção…
Tarefa de exemplo
Cartão
com alteração de arquivos
somente leitura
Primeira solicitação%@ · %@
As solicitações enviadas em cada passo estão no histórico do cartão.
Um responsável
Escolha automática pelos limites
Em paralelo
Um após o outro
Responsável e revisor
Várias rodadas
Os dois recebem o mesmo enunciado de forma independente
 executa · 
 revisa
 verifica a resposta
Até %d rodadas · uma resposta final
Orientações do agente
Modelo da tarefa
Execução conjunta
Importação de tíquetes
Transferência da resposta
Acordo em rodadas
Revisão do trabalho
Modo de análise
Assistente do editor
Execute
Faça o deploy
Mostre o resultado
Indique o texto da mensagem pronta.
O botão «%@» já existe. Mude o rótulo ou o texto.
A lista já tem %d mensagens. Exclua uma para adicionar outra.
Versão %@ · build %@
Histórico de versões…
Build aberto
Versão desconhecida
O histórico de versões está indisponível
Aguardando o lançamento
Cole o código de uso único do console do servidor.
O servidor não confirmou a conexão.
O código de registro expirou ou já foi usado.
O servidor recusou o registro do Mac.
O servidor retornou o erro %d.
Não foi possível ler o registro do Mac nas Chaves.
Não foi possível salvar o registro nas Chaves (%d).
Excluir o agente «%@»?
O perfil «%@» será removido do projeto junto com suas configurações e prompts.
Tarefas a transferir: %d. As etapas, o histórico e os resultados serão mantidos.
Primeiro adicione um agente para quem as tarefas possam ser transferidas.
Transferir as tarefas
Aguarde o fim das execuções ativas.
Excluir o agente
O agente não devolveu um resultado de verificação claro. Você pode repetir a instrução.
Falta esclarecer
Cronômetro parado em 
Execução atual: 
 · total da tarefa: 
Hora da última decisão: 
%d s
%d min
%d h
%d h %d min
Tokens nesta sessão: 
Tokens 
 · total 
Tempo 
Pausa 
Em curso 
Não foi possível reservar um grupo de processos próprio para a execução.
Não foi possível ler os dados das execuções anteriores
O registro do processo da execução anterior está danificado
Não foi possível verificar o processo da execução anterior · PID %d
Não foi possível ler o registro do processo da execução anterior
Aplicação · 
Preparação das alterações · 
Verificações · 
Execução · 
Revisão · 
Passo %d/2 · 
Foi escolhido o acesso total.
Arquivos adicionais exigem acesso à pasta de trabalho.
O isolamento está indisponível. 
Não foi possível ler o plano.
Os limites do trabalho exigem a fila da pasta.
Fila de triagem do projeto
O estado da execução anterior está sendo verificado
O cartão foi removido da fila pelo «Coordenador».
A permissão de gravação aguarda o fim do processo da execução anterior.
A solicitação exige acesso total aos arquivos. Agora a tarefa «%@» está gravando.
A tarefa «%@» trabalha com acesso total. A gravação está ocupada por enquanto.
O caminho solicitado «%@» está ocupado pela tarefa «%@».
A edição de arquivos está desativada nas configurações do agente.
Adicione ao projeto um desenvolvedor para quem o escopo possa ser transferido.
O projeto tem vários desenvolvedores. Escolha o destinatário em «Transferir».
Carregando o material do tíquete…
Não foi possível preparar o material do tíquete. 
Comparando os limites do Codex e do Claude Code…
Os limites do Codex e do Claude Code esgotaram. Repita a instrução após o reinício.
Especificando o plano de verificações…
Planeja a gravação · somente leitura
O responsável devolveu uma pergunta vazia.
Não foi possível especificar o plano das verificações gerais. As alterações do código estão salvas.
Fila da pasta · 
Não foi possível salvar o plano da etapa.
Aplicação
Verificações
Gravação
 · fila da pasta · 
Na fila · 
Dependência circular de tarefas. Verifique as dependências do plano.
O cartão de dependência %@ não foi encontrado.
A dependência «%@» não tem resultado bem-sucedido. A instrução foi salva no rascunho.
o resultado da tarefa «%@»
o fim do processo da execução anterior
 · a pasta de trabalho está ocupada
%@ · aguarda a tarefa «%@»
Para continuar as alterações é preciso a lista exata de arquivos. 
As alterações preparadas estão indisponíveis.
Aplica as alterações
Não foi possível salvar a atribuição.
Novo conflito em «%@».
Preparam a resposta final
Arquivos da etapa
conexão
Depois de esgotar o limite é preciso conferir o resultado do comando já iniciado antes de continuar.
Aguarda o limite · 
Aguarda o limite · os responsáveis disponíveis esgotaram o limite
O responsável devolveu um resultado de etapa vazio.
Não foi possível especificar os arquivos das alterações. 
Não foi possível continuar com os limites de gravação anteriores. 
Arquivos preparados: %@
A execução foi parada pelo usuário. Respostas recebidas: %d.
O escopo está salvo. O destinatário está indisponível. Escolha um desenvolvedor em «Transferir».
Anexo · 
Pergunta
Abrir a imagem em tamanho completo
Mostrar no Finder — 
Resta um conflito em «%@».
O arquivo mudou durante a aplicação de «%@».
O arquivo já mudou.
 Confira os arquivos após a reversão incompleta: 
Não foi possível ler «%@».
Esperava-se um arquivo comum «%@».
O caminho de «%@» mudou.
Conflito de criação, exclusão ou formato em «%@».
O Git não conseguiu mesclar «%@».
tokens
minutos
consumo de tokens
tempo trabalhado
todos os projetos
projeto
Sem projeto
Ainda não há medições
O consumo de tokens e o tempo aparecem depois das execuções: o Codex e o Claude Code informam os tokens ao terminar, e o tempo é contado pelo cronômetro da tarefa.
Nada corresponde aos filtros
Amplie o intervalo de datas ou remova o filtro de projeto, serviço e modelo.
Estatísticas de todos os projetos
Medida
Serviço
Codex e Claude
Todos os modelos
Período
De
até
Limpar os filtros
Total de tokens
tempo 
Entrada
destes, do cache 
Saída
por tarefa 
Tempo total
tokens 
Média por tarefa
Média por sessão
Tarefas
sessões %d
Consumo por dia
Tempo por dia
%d dias
Dia
Consumo por hora
Tempo por hora
horas de trabalho dos agentes
Hora
Por projeto
tarefas %d · sessões %d · 
Mostrar só o projeto «%@»
Tarefas mais caras
Tarefas mais longas
%d primeiras
 · tokens 
 · tempo 
Tarefas
 e 
 · sessões %d · 
Entrada 
 · saída 
Escuro
Claro
Bege
Não visto
tarefas: %d
tíquetes: %d
em curso: %d
sem execuções
aguardam resposta: %d
não vistos: %d
Escolhido
Trabalha · 
Sem execuções
Tíquetes %d · Tarefas %d
Tíquetes: %d · Tarefas internas: %d
Tíquetes: %d, tarefas internas: %d
Editor de prompts…
Mover para a esquerda
Mover para a direita
Excluir agente…
Gerenciamento do agente
Remover a estrela
Marcar com estrela
Trabalhando agora
%@, resultado não visto
Todos os grupos
Sem grupo
A conexão 
Para 
 não há arquivo de chave definido.
Não foi possível abrir o arquivo de chave 
Verifique as permissões do arquivo de chave 
Formato de chave inválido 
Endereço da fila inválido.
O servidor não retornou resposta HTTP.
 pede para repetir a atualização mais tarde.
%@ · HTTP %d. Repita a atualização.
O servidor está ocupado. Repita a atualização mais tarde.
 retornou um formato de dados inesperado.
O servidor retornou uma lista de páginas incompleta.
A fila mudou durante a leitura. Atualize-a mais uma vez.
Número de tíquete inválido.
%@ mudou durante o carregamento. Repita a atualização.
Não foi possível terminar de ler a conversa 
O tíquete não precisa mais de resposta do suporte.
Lendo os grupos do servidor…
Verificando os tíquetes que precisam de resposta…
O agente não está mais disponível.
A fila «Precisam de resposta» não tem tíquete com o número «%@».
Nada corresponde ao número «%@» no grupo «%@». Esses tíquetes estão nos grupos: 
Carregando %d de %d · %@
Atualizado às %@ · %d de %d
. Carregamento interrompido: 
Não foi possível atualizar. 
Número do tíquete
Limpar a busca por número
Busca por número de tíquete no grupo escolhido
Servidor
Tarefas internas
Precisam de resposta
Grupo
No servidor · %d
No servidor · —
Carregados pelo agente · %d
Atualizar os tíquetes
Enviados para triagem: %d
Triagem · %d
Carregamento parado.
Parar o carregamento
Largura do quadro
%d por cento
Novo
Aguardando o cliente
Aguardando decisão externa
Resolvido
Pronto para implementação
Em implementação
Fechado
Não indicado
Usuário
Sistema
Autor não indicado
O servidor retornou um formato de tíquete inesperado.
Responsável
Sem atribuição
Criado
Sem dados
Mensagens
Status
Autor
Dados do tíquete
Conversa no WMS
O tíquete ainda não tem mensagens.
Nota interna
exportação · HTTP %d
A saída JSON passa de 1 MB.
A exportação não indica o servidor WMS conectado.
 mudou. Atualize o tíquete pelo servidor ou obtenha uma exportação recente.
A exportação está indisponível. Verifique a validade do link.
Não foi possível ler o JSON.
Endereço de tíquete inválido.
Linha %d: %@
A hora do reinício está indisponível
O reinício já ocorreu
%d d %d h até o reinício
%d h %d min até o reinício
%d min até o reinício
< 1 min até o reinício
Carregando…
Não foi possível abrir este arquivo como foto.
Meu perfil
Idioma da interface
Os textos sem tradução ficam em russo.
Aparência
Foto no chat
Escolher foto…
Substituir a foto…
Redefinir
Dicionário de ditado
A grafia correta substitui as variantes reconhecidas. Liste as variantes separadas por vírgulas. A nova regra vale a partir da próxima vez que o microfone for ligado.
Ainda está vazio.
Alterar
Excluir
Excluir 
Adicionar entrada
Grafia correta
Variantes de reconhecimento separadas por vírgulas
Mensagens prontas
Botões abaixo do campo de mensagem no cartão. Um toque insere o texto onde está o cursor. O rótulo pode ficar vazio — o botão mostrará o começo da frase.
Adicionar mensagem
Texto da mensagem
Rótulo do botão, se precisar ser mais curto
Permita que o AI - Command Center use o microfone nas configurações do sistema.
O ditado terminou com atraso. O texto reconhecido está salvo.
Ditar
Conectando…
Terminar
Reconhecendo…
Você pode fazer pausas. Toque em «Terminar» quando o texto estiver pronto.
Suporte técnico
Desenvolvedor
Especialista de marketing
O aplicativo fechou durante uma execução. Verifique o estado da tarefa antes de repetir.
O catálogo não tem o agente do projeto «
A versão do arquivo do espaço de trabalho não é compatível.
Não foi possível abrir %@. %@
O armazenamento está indisponível. %@
Não foi possível salvar as alterações. %@
Não foi possível salvar o rascunho. 
O coordenador encontrou uma execução concluída sem resultado salvo. A instrução foi restaurada no rascunho.
Os dados de origem do cartão mudaram. Compare o resultado anterior com o novo enunciado.
Indique a área e o responsável.
O projeto da importação não foi encontrado. Escolha um projeto no quadro.
O agente «%@ · %@» já está no catálogo. Mude o responsável ou a área antes de importar.
Não foi possível salvar as alterações.
Agente não encontrado.
Já existe no catálogo um agente com este nome e esta área.
Primeiro aguarde o fim das tarefas ativas do agente.
Escolha outro agente para transferir as tarefas.
A tarefa foi aceita por 
Espaço de trabalho não encontrado.
Nenhuma verificação está descrita para os recursos comuns.
Nenhum destino de transferência foi indicado.
O destino pode ser indicado apenas para uma transferência.
O responsável não indicou os arquivos de gravação.
Caminho «%@» inválido.
O caminho «%@» coincide com o nome de um arquivo temporário do editor.
O caminho «%@» exige a fila da pasta de trabalho.
O caminho «%@» não é um arquivo comum com um único link.
«%@» precisa de um diretório pai existente.
a verificação da sandbox de arquivos terminou com o código %d
Execução
Transferência
Origem atualizada
Removido da fila
Material do tíquete
Plano da etapa
Alterações aplicadas
Cópias das alterações
Enviado à CLI
Transferido ao agente
Recebido do agente
Limite do responsável
Continuação após o limite
Parado
Interrompido
Etapa concluída
Ajuste do plano
Erro de execução
Erro de verificações
Verificações bloqueadas
Erro de transferência
Ação permitida
Ação recusada
Conclusão
Trabalho
Revisão
acesso total
Para triagem
Na fila
Aguarda resposta
Tokens
Tempo
7 dias
30 dias
90 dias
Todo o período
Intervalo
Arquivar automaticamente tarefas concluídas
Agente para restaurar a tarefa
Arquivo de tarefas
O arquivo está indisponível.
Arquivar tarefa
As tarefas concluídas sem rascunhos nem resultados não lidos serão arquivadas.
O arquivo está vazio
Arquivada em %@
Há identificadores de tarefas duplicados no espaço de trabalho.
Restaurar ao quadro
Anexos
Escolha uma tarefa arquivada
Dias desde a última alteração
Adicione um agente ao projeto para restaurar a tarefa ao quadro.
A tarefa arquivada não foi encontrada.
Nenhuma tarefa encontrada
Configurações do projeto…
Não foi possível arquivar a tarefa. %@
Não foi possível ler a conversa da tarefa.
A conversa está vazia.
Pesquisar tarefas e conversas
Página anterior
Próxima página
Página %d
Rascunho
Escolha um agente do projeto para restaurar a tarefa.
Conexões dos agentes…
Conexões dos agentes
Navegador
Navegador do projeto
Abrir navegador do projeto…
Inicie sessão no site nesta janela. Os agentes usam a sessão do navegador deste projeto.
Nome de host em ~/.ssh/config
Usa as chaves SSH deste Mac e chaves de host verificadas.
Usuário FTP
Senha FTP (Chaves)
Exigir TLS
Digite um endereço que comece com http:// ou https://.
Digite um nome de host SSH de ~/.ssh/config.
Digite um servidor FTP ou FTPS e um nome de usuário.
Não foi possível salvar as conexões do projeto.
A senha FTP contém caracteres de controle inválidos.
Não foi possível salvar a senha FTP nas Chaves (%d).
Não foi possível ler a senha FTP nas Chaves (%d).
Salve a senha FTP nas configurações de conexão do projeto.
Não foi possível iniciar a conexão local das ferramentas do projeto.
Ação no navegador
Comando SSH
Envio de arquivo por FTP
%d bytes
O agente atingiu seu limite após agir em um sistema externo. Verifique o resultado antes de reiniciar.
Rápida
Ultrarrápida
Velocidade
Normal
Velocidade de resposta para %@: a aceleração consome o limite mais rápido
Velocidade %@
A velocidade não foi aplicada
Valor inválido em agent.modelDefaults.%@.speed: «%@».
A velocidade %@ «%@» está indisponível para o modelo escolhido: redefinida para «Normal».
Analisando a solicitação
Lendo arquivos
Pesquisando no projeto
Pesquisando na internet
Usando uma ferramenta
Preparando um plano
Processando a solicitação
Última atividade há %@
Rodada %d de %d
Sessão / tarefa inteira
Total
Sem atribuição
Leituras do cache %@ · saída %@
Tokens da execução
As novas tarefas com permissão de escrita são executadas sem isolamento de arquivos e usam a fila de escrita compartilhada.
Nenhum servidor de retransmissão configurado.
"""#)
