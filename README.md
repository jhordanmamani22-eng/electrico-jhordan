# Sistema experto eléctrico

Aplicación web Flask con PostgreSQL para realizar diagnósticos eléctricos.

## Ejecutar localmente

1. Crea el entorno virtual e instala las dependencias:

   ```powershell
   py -3.13 -m venv venv
   .\venv\Scripts\Activate.ps1
   pip install -r requirements.txt
   ```

2. Si todavía no tienes `.env`, copia `.env.example` y configura tus credenciales. No sobrescribas un `.env` que ya tenga tu configuración:

   ```powershell
   if (-not (Test-Path .env)) { Copy-Item .env.example .env }
   ```

3. Crea la base de datos `sistema_experto_db` en PostgreSQL y carga el esquema y los datos de diagnóstico. El script está en UTF-8, conserva las consultas históricas y puede ejecutarse de nuevo:

   ```powershell
   $env:PGCLIENTENCODING = "UTF8"
   psql -v ON_ERROR_STOP=1 -U postgres -d sistema_experto_db -f sql/esquema_y_datos.sql
   ```

   En pgAdmin 4, abre Query Tool conectado a `sistema_experto_db`, verifica que la codificación de cliente sea UTF-8 y ejecuta el contenido completo de `sql/esquema_y_datos.sql`. La transacción se revierte ante un error y no elimina el historial.

4. Inicia la aplicación:

   ```powershell
   python app.py
   ```

Abre `http://127.0.0.1:5000`.

## Variables de entorno

- `DB_HOST`: servidor PostgreSQL.
- `DB_PORT`: puerto; normalmente `5432`.
- `DB_NAME`: nombre de la base de datos.
- `DB_USER`: usuario PostgreSQL.
- `DB_PASSWORD`: contraseña PostgreSQL.
- `DB_SSLMODE`: modo SSL cuando el proveedor lo exige, por ejemplo `require`.
- `DATABASE_URL`: alternativa usada por varios proveedores de hosting. Tiene prioridad sobre las variables anteriores.

Nunca subas `.env`, contraseñas ni cadenas de conexión a GitHub.

## Subir a GitHub

Desde la carpeta del proyecto, después de revisar los cambios:

```powershell
git status
git add .
git commit -m "Mejora diagnóstico eléctrico y despliegue en Render"
git push origin main
```

El repositorio y la rama `main` ya están configurados en este proyecto; no es necesario volver a ejecutar `git init` ni agregar `origin`.

## Desplegar en Render

1. En Render, crea o selecciona una base PostgreSQL con codificación UTF8 y un servicio **Web Service** conectado a este repositorio y a la rama `main`.
2. Carga las semillas en la base de Render ejecutando `sql/esquema_y_datos.sql` con una conexión externa (por ejemplo, con pgAdmin 4 o `psql`). Usa la URL externa de la base desde tu equipo; no guardes esa URL en el repositorio.
3. En las variables de entorno del Web Service, configura `DATABASE_URL` con la **Internal Database URL** de la base de Render y `FLASK_DEBUG=false`. Si el proveedor requiere SSL, configura `DB_SSLMODE=require`.
4. Usa `pip install -r requirements.txt` como comando de compilación. El `Procfile` inicia Gunicorn enlazado a `0.0.0.0` y al puerto `PORT` que Render asigna; si defines un Start Command manualmente, usa:

   ```sh
   gunicorn app:app --bind 0.0.0.0:$PORT
   ```

5. Sube los cambios a GitHub. Si el despliegue automático está activado, Render iniciará un nuevo despliegue; si no, pulsa **Manual Deploy**. Revisa los logs y abre la URL pública cuando el servicio indique que está disponible.

Para cargar el esquema desde PowerShell usando la URL externa de Render, establece temporalmente esa URL en `RENDER_DATABASE_URL` y ejecuta:

```powershell
$env:PGCLIENTENCODING = "UTF8"
psql -v ON_ERROR_STOP=1 "$env:RENDER_DATABASE_URL" -f "sql\esquema_y_datos.sql"
```
