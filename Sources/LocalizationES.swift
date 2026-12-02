/// Перевод интерфейса на испанский. Строка номер N соответствует ключу номер N в `buroKeys`.
let translationsES: [String:String] = buroTranslations(#"""
Se requiere confirmación
Solicitudes: %d
El modo de la ejecución actual es «%@».
El modo «%@» se aplicará en la próxima ejecución. Al detenerla, la petición vuelve al borrador.
Rechazar
Permitir hasta el final de la ejecución
Permitir una vez
A petición
Confirmar por mí
Bloquear solicitudes
Solo lectura
Carpeta de trabajo
Escritura paralela por archivos
Acceso completo
Elige un archivo de agente .
. También se leen los archivos con la antigua extensión .buroagent.
Abrir
El archivo contiene todos los ajustes del agente, incluidas tus indicaciones y los textos de los prompts. Compártelo solo con quien confíes.
Exportar
Importar agente
El agente se añadirá al catálogo y al proyecto «%@». No se inicia ninguna ejecución.
Cancelar
Añadir agente
Responsable
Nombre del responsable
Área
Por ejemplo, desarrollo
Color del perfil
Color del bloque #%06X
 · Archivo de la versión 
Trabajo de Codex y Claude
Motor predeterminado
El archivo no define el modo: se aplica «%@».
Máximo de rondas: %d
Responsable en modo con revisor: 
Modelos y confirmaciones
Esfuerzo: 
Automático
modelo sin verificar
Confirmaciones: 
 · en el archivo «%@»
Aceptar «%@» del archivo
Sin esta opción, la confirmación automática se sustituye por «%@». El bloqueo de solicitudes se traslada tal cual.
Sustituciones al leer el archivo
Indicaciones y prompts
Los textos se muestran literalmente; las variables como {{history}} no se sustituyen.
propio
predeterminado
La plantilla define el encargo que recibe la CLI. Léela por completo.
Perfil: soporte
Perfil: desarrollo
Perfil: márketing
Perfil: propio
Se ha agotado el límite de %@.
No se pudo abrir la imagen
Agente
El archivo no se puede leer: se espera un objeto JSON con el formato «%@».
El archivo no tiene el campo format.
El archivo tiene otro formato: format = «%@», se necesita «%@».
El archivo no tiene el campo version.
La versión de formato %d no es compatible: la aplicación lee la versión %d.
El archivo no tiene el objeto agent.
El campo agent.name es obligatorio y no puede estar vacío.
El campo agent.agent es obligatorio y no puede estar vacío.
El campo agent.kind es obligatorio.
Valor no admitido en agent.kind: «%@». Disponibles: 
El campo agent.prompts.%@ debe ser una cadena.
Se omite la clave prompts.rules: las indicaciones del agente las traslada el campo rules.
Se omite la clave de prompt «%@»: la aplicación no la conoce.
El retrato «%@» es desconocido: se mantiene el estilo según el tipo de rol.
El campo agent.tileRGB está fuera del rango 0…16777215: %d.
Motor no admitido en agent.modelDefaults: «%@». Disponibles: 
El campo agent.modelDefaults.%@ debe ser un objeto.
El campo agent.modelDefaults.%@.model no puede estar vacío.
Valor no admitido en agent.modelDefaults.%@.effort: «%@».
Valor no admitido en agent.team: «%@». Disponibles: 
El campo agent.rounds está fuera del rango %d…%d: %d.
Motor no admitido en agent.approvalPolicies: «%@». Disponibles: 
Valor no admitido en agent.approvalPolicies.%@. Disponibles: 
Confirmaciones de %@: «%@» en el archivo → «%@».
Se omite el campo agent.%@: la aplicación no lo conoce.
El archivo del agente supera %d KiB (%d bytes) y no se lee.
El campo %@ debe ser una cadena.
Valor no admitido en %@: «%@». Disponibles: 
El campo %@ debe ser un número entero.
El campo %@ debe ser un objeto.
El modelo %@ «%@» no está verificado: el catálogo de modelos no está disponible.
El modelo %@ «%@» no está disponible: se ha elegido «Predeterminado de la CLI».
El esfuerzo %@ «%@» no está disponible para el modelo elegido: se restablece a «Automático».
Instala la CLI de %@ y repite la ejecución.
Se requiere iniciar sesión con ChatGPT. Abre Terminal y ejecuta codex login.
Se requiere iniciar sesión con la suscripción de Claude. Abre Terminal y ejecuta claude auth login.
Se ha agotado el límite de Claude Code.
Claude Code terminó con un error.
Herramienta · 
Prepara el resultado
Sesión de Claude Code abierta
Codex terminó con un error.
Ejecuta un comando
Modifica archivos
Trabaja en la tarea
Sesión de Codex abierta
Claude Code no activó «Confirmar por mí». Comprueba que Auto esté disponible para el modelo y la cuenta elegidos.
Claude Code no confirmó el modo automático.
Claude Code pidió iniciar sesión de nuevo. Pulsa «Iniciar sesión en Claude Code» en el menú del tablero o en la tarjeta y repite la petición.
%@ terminó sin resultado (código %d).
Documento
Imagen
¿Terminar las ejecuciones activas?
En AI - Command Center todavía trabajan responsables.
Seguir trabajando
Detener y salir
Nueva tarea
Añadir proyecto…
Coordinador…
Historial de versiones
Tú
Yo
Escribe la primera petición para esta tarea.
A los últimos mensajes
Planteamiento
Trabajo con el agente
Revisor
Como el agente
Añade al proyecto un agente al que se pueda transferir la tarea.
Título de la tarea
Guardar
Renombrar
Transferir
Etapa
Abrir en Finder
Etapa de la tarea
Tareas relacionadas · 
Sección de la tarjeta
Marcar como revisado
Leer en voz alta / parar
A la base de conocimiento
Aquí aparecerá el resultado del responsable.
Aún no hay ejecuciones.
Tiempo dedicado a esta entrada
Texto de la solicitud
El agente espera una respuesta a su pregunta en el chat
Modelo
Modelos
Ajustes de la ejecución
Responsable de reserva
Con puntuaciones iguales o sin datos de ninguno de los servicios.
Responsable de la tarea
Modo de ejecución
Máximo de rondas: 
Adjuntando archivos…
Iniciar sesión en Claude Code
Detener
Iniciar la tarea
Ejecutar la tarea
Analizar la tarea
Responder
Enviar
A la cola de mensajes de esta tarea
Enviar la petición
Indicación para el área «%@»
Aprobar
Deja la regla y las condiciones en las que puede aplicarse a otras tareas.
Acceso · 
Acceso
La carpeta de trabajo inicia al responsable en cuanto la carpeta queda libre. La escritura paralela planifica primero los archivos concretos. El acceso completo permite comandos con los permisos del usuario actual.
Confirmaciones de la próxima ejecución
Confirmaciones
Como el agente · 
Política de confirmaciones para la próxima ejecución manual en este chat.
Se guardará para una ejecución manual de un solo responsable, la elección automática o la ejecución previa a la revisión.
El agente no devolvió un pliego terminado ni una pregunta sobre él. Puedes repetir la petición.
No se pudo guardar la transferencia.
Elige otro agente del proyecto e indica la petición.
Espera a que termine la ejecución actual de la tarjeta.
De 
Transferir la tarea
A quién
Elige un agente
Petición
Transferir e iniciar
Sin refuerzo
Mínimo
Bajo
Medio
Alto
Muy alto
Máximo
Ultra
Predeterminado de la CLI
Esfuerzo
Ultra · con delegación
Nivel de razonamiento para %@
Refuerzo de %@
Predeterminado
Otro modelo…
Modelo para %@
Modelo de %@
Identificador del modelo
Aplicar
Introduce el identificador de un modelo disponible en tu CLI.
Sesión
Semana
Reinicio 
No se pudo abrir el canal de comunicación con el agente.
App Server rechazó la solicitud de Codex.
App Server no abrió la sesión de Codex.
Codex no aplicó el modo de confirmaciones elegido. Revisa las restricciones de los ajustes de Codex.
Codex no confirmó los límites exactos de escritura antes de empezar.
Codex no aplicó el nivel de acceso elegido. Revisa las restricciones de los ajustes de Codex.
La sesión de Codex se interrumpió antes de recibir la respuesta.
El agente devolvió una respuesta vacía.
Carpeta  
Acceso a la red
Entrada en el terminal
Ejecución de comandos
Modificación de archivos
Carpeta solicitada para escritura  
Permisos adicionales
App Server terminó antes de recibir la respuesta.
No se pudo conectar el micrófono de entrada. Revisa los ajustes de sonido de macOS.
El registro no tiene un enlace válido al chat de Codex
El historial de ejecuciones de Codex no está disponible temporalmente
El historial de Codex no tiene registro de esta ejecución
Codex no confirmó el final de la ejecución
El historial de Codex no contiene una hora de finalización válida
Coordinador
Comprobación %@
Volver a comprobar
Cerrar
Proyecto
Todos los proyectos
Sección
Tareas actuales
Registro de liberaciones
¿Detener la ejecución?
«%@». La petición se guardará en el borrador y la escritura se liberará cuando se detenga el proceso.
Comprobando ejecuciones y asignaciones…
No hay ejecuciones ni bloqueos
Esperan para iniciarse
En curso
Esperan respuesta
Procesos de ejecuciones anteriores
Grupo de procesos %d
Se espera que termine el proceso que todavía retiene la escritura.
Estado sin confirmar
La tarjeta está en la cola sin ejecución planificada
Deteniendo…
Quitar de la cola
Detener…
Hora de inicio
Tiempo de espera
Activo
Se puede liberar
Escritura en Finder
Quitar la asignación
Comprobado %@
Recursos de escritura (%d)
Aún no hay asignaciones liberadas
Reanudado %@
Esperan escritura · 
Las tareas se están ejecutando
Hay resultados sin revisar
Tareas internas · 
Triaje de tickets · 
 · n.º 
En revisión
Tablero de tareas
Añadir proyecto
Elige una tarea del tablero
Aquí se abrirá su conversación.
El agente se ha añadido al proyecto «%@».
Entendido
Estadísticas
Estadísticas del proyecto
PROYECTOS
Elegir proyecto
EN EL PROYECTO
Todas las tareas
AGENTES
Aún no hay agentes
Carpeta del proyecto
En el proyecto actual
Arrástralo al tablero del proyecto actual
Ajustes del agente…
Añadir al proyecto actual
Exportar…
Carpeta del proyecto en Finder
Proyectos y filtros del tablero
Agentes: %d   /   Tareas: %d
Esperan respuesta %d
Ajustes…
Fondo del proyecto…
Mostrar la columna «Listo»
Plegar las columnas sin tareas
Nuevo espacio de trabajo
Importar agente…
Añadir del catálogo
Acceso desde el teléfono…
Iniciar sesión en Claude Code…
Tarjetas del registro leídas: %d
Importar un agente
Importar un agente desde un archivo .
Restablecer el filtro
Buscar una tarea
Importación
Esperan triaje: %d
Quitar los que esperan
Leyendo la exportación…
Esperan respuesta · %d
No hay tareas marcadas
Tareas marcadas
Etapa de trabajo del agente en AI - Command Center
Plegar la columna «%@»
, tareas: %d
, resultados sin revisar: %d
. Plegar la columna
Añadir tarea
No hay tareas
. Desplegar la columna
. La columna está plegada. Desplegar
Los ajustes del agente «%@ · %@» se han exportado a un archivo.
No se pudo exportar el agente. 
No se pudo leer el archivo del agente. 
%@ · Tickets leídos: %d
 · Fuera de la cola de respuesta: %d
. Omitidos: %d. %@
Indica la escritura correcta del término.
«%@» ya está asignado a la escritura «%@».
El diccionario ya tiene %d entradas. Elimina una para añadir otra.
Archivo no encontrado
Abrir «
» en el visor
Abrir 
Abrir en el visor
Mostrar en Finder
Abrir en una aplicación
Copiar la ruta
Quitar 
No se pudo aceptar el archivo.
Arrastra un archivo desde Finder.
No se pudo leer la imagen arrastrada.
No se pudo leer el adjunto.
Arrastra archivos o pégalos en el texto con ⌘V
Elegir archivos…
Documentos
Abrir el visor
Hojear todos los documentos de la tarea en una ventana aparte
Aún no hay documentos.
 de 
 (⌥ con la flecha)
Documento anterior
Documento siguiente
Tamaño real
Ajustar a la ventana
No se pudo mostrar «%@».
No se encontró el archivo «%@».
Ábrelo en una aplicación con el botón de arriba a la derecha.
Elige un archivo: 
El agente ya está eliminado.
Tarjeta no encontrada.
No se pudo guardar la tarjeta.
Nuevo proyecto
Añadir
Elegir la carpeta del proyecto…
Nombre del proyecto
Ajustes del agente
Avatar
Por ejemplo, soporte
Perfil
Soporte
Desarrollo
Márketing
Propio
Color del bloque
Confirmaciones predeterminadas para los chats
Modelos predeterminados
Hace el trabajo
Escribe la revisión
En cuanto las conclusiones coincidan, aparecerá la respuesta final en la tarjeta.
Conocimientos e indicaciones del propietario
Ambos responsables reciben estas indicaciones al iniciar una tarea de esta área.
Tarea
Nombre de la tarea
Quitar de la tarea
Guardando…
Crear la tarea
Crear y poner en marcha
Crear la tarea y entregarla de inmediato al responsable
Importar
Enlace a la exportación de un ticket o una lista
Elegir un archivo JSON…
Analizar según los ajustes del agente
Cada ticket aparecerá en el tablero como una tarjeta propia. Una nueva importación actualizará la conversación.
El dictado en el idioma elegido no está disponible ahora en macOS.
Permite el reconocimiento de voz para AI - Command Center en los ajustes del sistema.
Elige un micrófono de entrada en los ajustes de sonido de macOS.
Queda %@
Copiar al portapapeles
Copiado
Mensaje sobre la tarea
Planteamiento de la tarea
El puerto %d no está disponible.
El espacio de trabajo aún no está abierto.
El puerto %d se está liberando…
El puerto %d está ocupado o cerrado. 
Acceso desde el teléfono
Método de conexión
Por internet
Por Wi-Fi
Listo
Abrir el tablero para el teléfono
Código QR con el enlace para el teléfono
Enlace para el teléfono
Copiar
Comprobar en el Mac
Cambiar el código de acceso
Los teléfonos anteriores necesitarán un enlace nuevo.
El Mac no está conectado a Wi-Fi ni a Ethernet. El teléfono necesita una dirección en la misma red.
Puerto
Cómo instalarlo en Android
El enlace funciona solo en la red doméstica y solo con este código. Dentro de la red el intercambio no está cifrado, así que no abras el puerto a internet.
Conecta el Mac y el teléfono a la misma red Wi-Fi.
Apunta la cámara del teléfono al código QR y abre el enlace en Chrome.
En Chrome pulsa «⋮» y elige «Añadir a la pantalla de inicio»: aparecerá el icono «AI - Command Center».
Abre las tareas desde el icono: el código de acceso queda guardado en el navegador y no hace falta volver a escanear.
Pega el código de registro de un solo uso del Mac desde la consola del servidor.
Código de un solo uso
Registrar el Mac
Acceso por internet
El Mac está en línea
Conectando con el servidor…
Desconectado
¿Cerrar el acceso de este teléfono?
Cerrar el acceso
Conectar Android
Código QR de conexión de Android
Abre el escáner de QR en la aplicación de Android. Compara la huella en el teléfono y en el Mac y confirma el teléfono.
Copiar el enlace
Conectado
Hay que volver a conectar
Espera confirmación
La huella coincide
Revocar
asignación
La asignación pertenece a otra instancia o a otro ordenador
El proceso de AI - Command Center está activo · PID %d
No se pudo comprobar el proceso · PID %d
Sigue trabajando un proceso de la ejecución anterior
El proceso de AI - Command Center y sus ejecuciones anteriores han terminado
Una asignación externa requiere la confirmación del propietario. El registro no indica la ejecución
El registro no indica el chat del responsable
Codex confirma una ejecución activa
El historial no confirma el final de la ejecución indicada en el registro
La entrada del registro es más reciente que la ejecución terminada en Codex
ha terminado
se interrumpió o terminó con error
El historial de Codex ha confirmado que la ejecución %@
Intenso
Medio
Suave
Imagen personal
Fondo estándar
Pizarra
Medianoche
Grafito
Pinar
Índigo
Basalto
Carbón
Mar
Humo
Ciruela
Niebla
Hielo
Papel
Perla
Menta
Cielo
Guijarro
Polvo
Plata
Lino
Arena
Trigo
Café
Caramelo
Arcilla
Pergamino
Terracota
Kraft
Paja
Cacao
Este archivo no se pudo abrir como imagen.
No se pudo guardar el fondo del proyecto.
Un fondo propio del tablero ayuda a ver de inmediato en qué proyecto se trabaja. Las variantes listas están agrupadas por tema de apariencia y la imagen personal puede ser cualquier archivo.
Elegir imagen…
Reemplazar la imagen…
Restablecer el fondo
Saturación
Primero añade un proyecto.
Fondo del proyecto
Cada proyecto tiene su fondo de tablero: una variante lista para el tema de apariencia o una imagen personal.
Configurar el fondo…
Rellena la sección «
».
Para transferir una tarea, mantén {{command}} en la plantilla y {{previous}} en la transferencia de la respuesta y la revisión.
Error al guardar
Editor de prompts
Vista
Edición
Solicitud por tarjeta
Hay cambios sin guardar
Guardado
Guardar los prompts
¿Cerrar el editor y descartar los cambios sin guardar?
Descartar y cerrar
Seguir editando
Campos de la tarjeta: {{project}}, {{area}}, {{agent}}, {{rules}}, {{mode}}, {{reference}}, {{title}}, {{detail}}, {{history}}, {{command}}, {{documents}}
Campos de la transferencia: {{engine}}, {{author}}, {{previous}}, {{round}}, {{limit}}
Formato de respuesta de la CLI
Recuperar el texto del perfil
Comentar con Codex
Puedes preguntar cómo funciona la indicación o pedir que se modifique.
Redacción propuesta
Al editor
Codex prepara la respuesta
Parar
Pregunta o corrección
Pregunta o corrección…
Tarea de ejemplo
Tarjeta
con modificación de archivos
solo lectura
Primera solicitud%@ · %@
Las solicitudes enviadas en cada paso están en el historial de la tarjeta.
Un responsable
Elección automática por límites
En paralelo
Por turnos
Responsable y revisor
Varias rondas
Ambos reciben el mismo planteamiento de forma independiente
 ejecuta · 
 revisa
 comprueba la respuesta
Hasta %d rondas · una respuesta final
Indicaciones del agente
Plantilla de la tarea
Ejecución conjunta
Importación de tickets
Transferencia de la respuesta
Acuerdo por rondas
Revisión del trabajo
Modo de análisis
Asistente del editor
Ejecuta
Haz el despliegue
Muestra el resultado
Indica el texto del mensaje preparado.
El botón «%@» ya existe. Cambia la etiqueta o el texto.
La lista ya tiene %d mensajes. Elimina uno para añadir otro.
Versión %@ · compilación %@
Historial de versiones…
Compilación abierta
Versión desconocida
El historial de versiones no está disponible
Pendiente de publicación
Pega el código de un solo uso de la consola del servidor.
El servidor no confirmó la conexión.
El código de registro ha caducado o ya se ha usado.
El servidor rechazó el registro del Mac.
El servidor devolvió el error %d.
No se pudo leer el registro del Mac en el Llavero.
No se pudo guardar el registro en el Llavero (%d).
¿Eliminar al agente «%@»?
Se eliminará del proyecto el perfil «%@» junto con sus ajustes y prompts.
Tareas por transferir: %d. Sus etapas, historial y resultados se conservarán.
Primero añade un agente al que se puedan transferir las tareas.
Transferir las tareas
Espera a que terminen las ejecuciones activas.
Eliminar el agente
El agente no devolvió un resultado de comprobación claro. Puedes repetir la petición.
Queda por precisar
Temporizador detenido en 
Ejecución actual: 
 · total de la tarea: 
Hora de la última decisión: 
%d s
%d min
%d h
%d h %d min
Tokens de esta sesión: 
Tokens 
 · total 
Tiempo 
Pausa 
En curso 
No se pudo reservar un grupo de procesos propio para la ejecución.
No se pudieron leer los datos de las ejecuciones anteriores
El registro del proceso de la ejecución anterior está dañado
No se pudo comprobar el proceso de la ejecución anterior · PID %d
No se pudo leer el registro del proceso de la ejecución anterior
Aplicación · 
Preparación de cambios · 
Comprobaciones · 
Ejecución · 
Revisión · 
Paso %d/2 · 
Se ha elegido el acceso completo.
Los archivos adicionales requieren acceso a la carpeta de trabajo.
El aislamiento no está disponible. 
No se pudo leer el plan.
Los límites del trabajo requieren la cola de la carpeta.
Cola de triaje del proyecto
Se comprueba el estado de la ejecución anterior
La tarjeta se ha quitado de la cola desde «Coordinador».
El permiso de escritura espera a que termine el proceso de la ejecución anterior.
La solicitud requiere acceso completo a los archivos. Ahora escribe la tarea «%@».
La tarea «%@» trabaja con acceso completo. La escritura está ocupada por ahora.
La ruta solicitada «%@» está ocupada por la tarea «%@».
La edición de archivos está desactivada en la configuración del agente.
Añade al proyecto un desarrollador al que se pueda transferir el pliego.
El proyecto tiene varios desarrolladores. Elige el destinatario con «Transferir».
Cargando el material del ticket…
No se pudo preparar el material del ticket. 
Comparando los límites de Codex y Claude Code…
Los límites de Codex y Claude Code están agotados. Repite la petición tras el reinicio.
Precisando el plan de comprobaciones…
Planifica la escritura · solo lectura
El responsable devolvió una pregunta vacía.
No se pudo precisar el plan de comprobaciones generales. Los cambios del código están guardados.
Cola de la carpeta · 
No se pudo guardar el plan de la etapa.
Aplicación
Comprobaciones
Escritura
 · cola de la carpeta · 
En cola · 
Dependencia circular de tareas. Revisa las dependencias del plan.
No se encontró la tarjeta de dependencia %@.
La dependencia «%@» no tiene un resultado correcto. La petición se ha guardado en el borrador.
el resultado de la tarea «%@»
el final del proceso de la ejecución anterior
 · la carpeta de trabajo está ocupada
%@ · espera la tarea «%@»
Para continuar los cambios se necesita la lista exacta de archivos. 
Los cambios preparados no están disponibles.
Aplica los cambios
No se pudo guardar la asignación.
Conflicto repetido en «%@».
Preparan la respuesta final
Archivos de la etapa
conexión
Tras agotar el límite hay que comprobar el resultado del comando ya iniciado antes de continuar.
Espera el límite · 
Espera el límite · los responsables disponibles han agotado su límite
El responsable devolvió un resultado de etapa vacío.
No se pudieron precisar los archivos de los cambios. 
No se pudo continuar con los límites de escritura anteriores. 
Archivos preparados: %@
La ejecución fue detenida por el usuario. Respuestas recibidas: %d.
El pliego está guardado. El destinatario no está disponible. Elige un desarrollador con «Transferir».
Adjunto · 
Pregunta
Abrir la imagen a tamaño completo
Mostrar en Finder — 
Queda un conflicto en «%@».
El archivo cambió al aplicar «%@».
El archivo ya ha cambiado.
 Revisa los archivos tras la reversión incompleta: 
No se pudo leer «%@».
Se esperaba un archivo normal «%@».
La ruta de «%@» ha cambiado.
Conflicto de creación, eliminación o formato en «%@».
Git no pudo combinar «%@».
tokens
minutos
gasto de tokens
tiempo trabajado
todos los proyectos
proyecto
Sin proyecto
Aún no hay mediciones
El gasto de tokens y el tiempo aparecerán tras las ejecuciones: Codex y Claude Code informan de los tokens al terminar y el tiempo lo cuenta el temporizador de la tarea.
Nada coincide con los filtros
Amplía el intervalo de fechas o quita el filtro de proyecto, servicio y modelo.
Estadísticas de todos los proyectos
Medida
Servicio
Codex y Claude
Todos los modelos
Periodo
Del
al
Restablecer los filtros
Tokens en total
tiempo 
Entrada
de ellos de caché 
Salida
por tarea 
Tiempo total
tokens 
Media por tarea
Media por sesión
Tareas
sesiones %d
Gasto por días
Tiempo por días
%d días
Día
Gasto por horas
Tiempo por horas
horas de trabajo de los agentes
Hora
Por proyectos
tareas %d · sesiones %d · 
Mostrar solo el proyecto «%@»
Tareas más costosas
Tareas más largas
primeras %d
 · tokens 
 · tiempo 
Tareas
 y 
 · sesiones %d · 
Entrada 
 · salida 
Oscura
Clara
Beige
Sin revisar
tareas: %d
tickets: %d
en curso: %d
sin ejecuciones
esperan respuesta: %d
sin revisar: %d
Elegido
Trabaja · 
Sin ejecuciones
Tickets %d · Tareas %d
Tickets: %d · Tareas internas: %d
Tickets: %d, tareas internas: %d
Editor de prompts…
Mover a la izquierda
Mover a la derecha
Eliminar el agente…
Gestión del agente
Quitar la estrella
Marcar con una estrella
Trabaja ahora
%@, resultado sin revisar
Todos los grupos
Sin grupo
La conexión 
Para 
 no se ha indicado el archivo de clave.
No se pudo abrir el archivo de clave 
Revisa los permisos del archivo de clave 
Formato de clave incorrecto 
Dirección de la cola incorrecta.
El servidor no devolvió respuesta HTTP.
 pide repetir la actualización más tarde.
%@ · HTTP %d. Repite la actualización.
El servidor está ocupado. Repite la actualización más tarde.
 devolvió un formato de datos inesperado.
El servidor devolvió una lista de páginas incompleta.
La cola cambió durante la lectura. Actualízala otra vez.
Número de ticket incorrecto.
%@ cambió durante la carga. Repite la actualización.
No se pudo terminar de leer la conversación 
El ticket ya no necesita respuesta de soporte.
Leyendo los grupos del servidor…
Comprobando los tickets que necesitan respuesta…
El agente ya no está disponible.
La cola «Necesitan respuesta» no tiene ningún ticket con el número «%@».
No hay nada con el número «%@» en el grupo «%@». Esos tickets están en los grupos: 
Cargando %d de %d · %@
Actualizado a las %@ · %d de %d
. Carga interrumpida: 
No se pudo actualizar. 
Número de ticket
Restablecer la búsqueda por número
Búsqueda por número de ticket en el grupo elegido
Servidor
Tareas internas
Necesitan respuesta
Grupo
En el servidor · %d
En el servidor · —
Cargados por el agente · %d
Actualizar los tickets
Enviados a triaje: %d
Analizar · %d
Carga detenida.
Detener la carga
Ancho del tablero
%d por ciento
Nuevo
Esperamos al cliente
Esperamos una decisión externa
Resuelto
Listo para implementar
En implementación
Cerrado
Sin indicar
Usuario
Sistema
Autor sin indicar
El servidor devolvió un formato de ticket inesperado.
Responsable
Sin asignar
Creado
Sin datos
Mensajes
Estado
Autor
Datos del ticket
Conversación en WMS
El ticket aún no tiene mensajes.
Nota interna
exportación · HTTP %d
La salida JSON supera 1 MB.
La exportación no indica el servidor WMS conectado.
 ha cambiado. Actualiza el ticket desde el servidor o consigue una exportación nueva.
La exportación no está disponible. Comprueba la validez del enlace.
No se pudo leer el JSON.
Dirección del ticket incorrecta.
Línea %d: %@
La hora de reinicio no está disponible
El reinicio ya se ha producido
%d d %d h para el reinicio
%d h %d min para el reinicio
%d min para el reinicio
< 1 min para el reinicio
Cargando…
Este archivo no se pudo abrir como fotografía.
Mi perfil
Idioma de la interfaz
Las cadenas sin traducir se quedan en ruso.
Apariencia
Foto en el chat
Elegir foto…
Reemplazar la foto…
Restablecer
Diccionario de dictado
La escritura correcta sustituye las variantes reconocidas. Enumera las variantes separadas por comas. La regla nueva se aplica la próxima vez que se active el micrófono.
Aún está vacío.
Cambiar
Eliminar
Eliminar 
Añadir entrada
Escritura correcta
Variantes de reconocimiento separadas por comas
Mensajes preparados
Botones bajo el campo de mensaje de la tarjeta. Al pulsarlos se inserta el texto donde está el cursor. La etiqueta puede quedar vacía: en el botón se verá el comienzo de la frase.
Añadir mensaje
Texto del mensaje
Etiqueta del botón, si hace falta más corta
Permite a AI - Command Center usar el micrófono en los ajustes del sistema.
El dictado terminó con retraso. El texto reconocido está guardado.
Dictar
Conectando…
Terminar
Reconociendo…
Puedes hacer pausas. Pulsa «Terminar» cuando el texto esté listo.
Soporte técnico
Desarrollador
Especialista de márketing
La aplicación se cerró durante una ejecución. Revisa el estado de la tarea antes de repetirla.
En el catálogo falta el agente del proyecto «
La versión del archivo del espacio de trabajo no es compatible.
No se pudo abrir %@. %@
El almacenamiento no está disponible. %@
No se pudieron guardar los cambios. %@
No se pudo guardar el borrador. 
El coordinador encontró una ejecución terminada sin resultado guardado. La petición se ha restaurado en el borrador.
Los datos de origen de la tarjeta han cambiado. Compara el resultado anterior con el nuevo planteamiento.
Indica el área y el responsable.
No se encontró el proyecto para la importación. Elige un proyecto en el tablero.
El agente «%@ · %@» ya está en el catálogo. Cambia el responsable o el área antes de importarlo.
No se pudieron guardar los cambios.
Agente no encontrado.
Ya hay en el catálogo un agente con ese nombre y esa área.
Primero espera a que terminen las tareas activas del agente.
Elige otro agente para transferir las tareas.
La tarea la ha aceptado 
Espacio de trabajo no encontrado.
No se describe ninguna comprobación para los recursos comunes.
No se indica el destino del traslado.
El destino solo puede indicarse para un traslado.
El responsable no indicó los archivos de escritura.
Ruta «%@» incorrecta.
La ruta «%@» coincide con el nombre de un archivo temporal del editor.
La ruta «%@» requiere la cola de la carpeta de trabajo.
La ruta «%@» no es un archivo normal con un único enlace.
«%@» necesita un directorio padre existente.
la comprobación del sandbox de archivos terminó con el código %d
Ejecución
Transferencia
Origen actualizado
Quitado de la cola
Material del ticket
Plan de la etapa
Cambios aplicados
Copias de los cambios
Enviado a la CLI
Transferido al agente
Recibido del agente
Límite del responsable
Continuación tras el límite
Detenido
Interrumpido
Etapa terminada
Precisión del plan
Error de ejecución
Error de comprobaciones
Comprobaciones bloqueadas
Error de transferencia
Acción permitida
Acción rechazada
Conclusión
Trabajo
Revisión
acceso completo
Por clasificar
En cola
Espera respuesta
Tokens
Tiempo
7 días
30 días
90 días
Todo el tiempo
Intervalo
Archivar automáticamente las tareas completadas
Agente para restaurar la tarea
Archivo de tareas
El archivo no está disponible.
Archivar tarea
Se archivarán las tareas finalizadas que no tengan borradores ni resultados sin leer.
El archivo está vacío
Archivada el %@
Hay identificadores de tareas duplicados en el espacio de trabajo.
Restaurar al tablero
Archivos adjuntos
Elige una tarea archivada
Días desde el último cambio
Añade un agente al proyecto para restaurar la tarea al tablero.
No se encontró la tarea archivada.
No se encontraron tareas
Configuración del proyecto…
No se pudo archivar la tarea. %@
No se pudo leer la conversación de la tarea.
La conversación está vacía.
Buscar en tareas y conversaciones
Página anterior
Página siguiente
Página %d
Borrador
Elige un agente del proyecto para restaurar la tarea.
Conexiones de agentes…
Conexiones de agentes
Navegador
Navegador del proyecto
Abrir navegador del proyecto…
Inicia sesión en el sitio en esta ventana. Los agentes usan la sesión del navegador de este proyecto.
Nombre de host de ~/.ssh/config
Usa las claves SSH de este Mac y las claves de host verificadas.
Usuario FTP
Contraseña FTP (Llavero)
Exigir TLS
Introduce una dirección que empiece por http:// o https://.
Introduce un nombre de host SSH de ~/.ssh/config.
Introduce un servidor FTP o FTPS y un nombre de usuario.
No se pudieron guardar las conexiones del proyecto.
La contraseña FTP contiene caracteres de control no válidos.
No se pudo guardar la contraseña FTP en el Llavero (%d).
No se pudo leer la contraseña FTP del Llavero (%d).
Guarda la contraseña FTP en los ajustes de conexiones del proyecto.
No se pudo iniciar la conexión local de las herramientas del proyecto.
Acción en el navegador
Comando SSH
Subida de archivo por FTP
%d bytes
El agente alcanzó su límite tras actuar en un sistema externo. Verifica el resultado antes de reiniciar.
Rápida
Ultrarrápida
Velocidad
Normal
Velocidad de respuesta para %@: la aceleración consume el límite más rápido
Velocidad %@
La velocidad no se aplicó
Valor no admitido en agent.modelDefaults.%@.speed: «%@».
La velocidad %@ «%@» no está disponible para el modelo elegido: se restablece a «Normal».
Analizando la solicitud
Leyendo archivos
Buscando en el proyecto
Buscando en Internet
Usando una herramienta
Preparando un plan
Procesando la solicitud
Última actividad hace %@
Ronda %d de %d
Sesión / tarea completa
Total
Sin atribuir
Lecturas de caché %@ · salida %@
Tokens de la ejecución
Las tareas nuevas con permiso de escritura se ejecutan sin aislamiento de archivos y usan la cola de escritura compartida.
No hay servidor de retransmisión configurado.
"""#)
