# Planner

Planificador de tareas y reuniones para una persona o un equipo pequeño. Es **un
solo archivo HTML**: sin instalar nada, sin cuentas, sin nube de terceros y sin
internet. Tus datos se quedan en tu PC y, si trabajas en equipo, en una carpeta
compartida que ya uséis (OneDrive, SharePoint, una unidad de red).

- **Mi trabajo:** hoy, próximos 7 días, tablero, lista, calendario, completadas.
- **Equipo:** cada persona ve lo de todos; matriz de seguimiento por proyecto y
  persona, con arrastrar y soltar para repartir la carga.
- **Reuniones:** agenda, acta imprimible, bitácora continua y seguimiento de acuerdos.
- **Avisos:** resumen diario por aviso de Windows y/o correo, aunque el Planner esté cerrado.
- **Personalizable:** nombre, logo y color desde *Ajustes*.

## Requisitos

- Windows 10 u 11, con Edge o Chrome.
- PowerShell (viene con Windows). **No** hace falta ser administrador.
- Solo para los avisos por correo: **Outlook clásico** de escritorio.

## Puesta en marcha

1. Descarga el ZIP (botón **Code → Download ZIP** o la última versión en **Releases**)
   y descomprímelo donde quieras.
   - **Solo para ti:** en cualquier carpeta de tu PC.
   - **Para un equipo:** en una carpeta compartida que todos sincronicen
     (por ejemplo, una carpeta de SharePoint sincronizada con OneDrive).
2. Abre **`Iniciar Planner.bat`**. Se abre el navegador con el Planner y una ventana
   negra que debe quedar abierta mientras lo usas (puedes minimizarla).
3. Escribe tu nombre cuando lo pida. Listo.

Si Windows avisa de que el archivo viene de internet: clic derecho en el ZIP →
*Propiedades* → marca **Desbloquear** → *Aceptar*, y vuelve a descomprimir.

## Dónde quedan los datos

```
<carpeta del Planner>
   Iniciar Planner.bat       ← lo único que abres
   Planner.html              ← la app
   planner-servidor.ps1      ← servidor local (solo escucha en tu PC)
   planner-avisos.ps1        ← resumen diario (lo lanza Windows)
   tareas-<tu-nombre>.json   ← lo tuyo que ve el equipo (lo escribe el Planner)

C:\Users\<tú>\AppData\Local\Planner
   mis-datos.json            ← TODO lo tuyo, privadas incluidas. Nunca se comparte.
```

Cada persona escribe **solo su archivo** y lee los de los demás, así que nunca se
pisan cambios. Las tareas marcadas 🔒 *Privada* no salen de tu PC.

## Personalizarlo

*Ajustes → Personalizar*:

- **Nombre:** el que se ve arriba y en la pestaña del navegador.
- **Logo:** PNG, JPG o SVG de hasta 300 KB.
- **Color principal:** botones, marcas y resaltados.

Se guarda en el perfil de cada persona. Más ajustes útiles:

- *Ajustes → Tareas nuevas:* si nacen privadas o visibles para el equipo.
- *Ajustes → Directorio de participantes:* personas de otras áreas para las actas.
- *Reuniones:* qué días os reunís y a qué hora.

## Avisos: resumen diario

*Ajustes → Avisos → Resumen diario → **Activar**.* Cada día, a la hora elegida, te
llega lo **vencido**, lo que **vence hoy**, lo de los **próximos días**, lo que te
**han asignado** y los **acuerdos de reunión** a tu cargo, por:

- **Aviso de Windows** (notificación en la esquina), y/o
- **Correo** enviado desde tu propio Outlook, sin guardar contraseñas.

*Activar* crea una tarea programada de Windows a tu nombre (*Planner - resumen
diario*) que ejecuta `planner-avisos.ps1`. Si el PC estaba apagado a esa hora, el
aviso llega al encenderlo. *Enviar prueba* lo manda al momento. *Desactivar* la borra.

## Copias de seguridad

*Ajustes → Datos → Descargar* guarda todo en un archivo. *Restaurar* lo recupera.
Hazlo de vez en cuando.

## Privacidad

El servidor solo escucha en `localhost`: nadie de fuera de tu PC puede conectarse.
No hay telemetría ni llamadas a internet. El `.gitignore` deja fuera de este
repositorio cualquier archivo de datos (`tareas-*.json`, Excel generados).
