# Sistema experto eléctrico

Aplicación web Flask con PostgreSQL para realizar diagnósticos eléctricos.

## Ejecutar localmente

1. Crea el entorno virtual e instala las dependencias:

   ```powershell
   py -3.13 -m venv venv
   .\venv\Scripts\Activate.ps1
   pip install -r requirements.txt
   ```

2. Si todavía no tienes `.env`, copia `.env.example` y configura tus credenciales. No sobrescribas un archivo `.env` que ya tenga tu configuración:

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

La aplicación escucha en `PORT` si está definido y, en local, usa el puerto `5000` como alternativa. Abre `http://127.0.0.1:5000`.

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

Desde la carpeta del proyecto, revisa los cambios y súbelos a la rama `main` del remoto ya configurado:

```powershell
git status
git add .
git commit -m "Mejora diagnóstico eléctrico y despliegue en Render"
git push origin main
```

No es necesario volver a ejecutar `git init` ni agregar el remoto `origin`.

## Desplegar en Render

1. En Render, verifica que el servicio **Web Service** esté conectado al repositorio y a la rama `main`.
2. Configura el comando de compilación `pip install -r requirements.txt`. El `Procfile` inicia Gunicorn enlazado al puerto `PORT` de Render.
3. En las variables de entorno del servicio, configura `DATABASE_URL` con la **Internal Database URL** de la base PostgreSQL conectada. Añade `FLASK_DEBUG=false` y `DB_SSLMODE=require` solo si el proveedor exige SSL.
4. Antes del primer despliegue (o cuando cambie el esquema), ejecuta `sql/esquema_y_datos.sql` en la base de Render usando su **External Database URL** desde pgAdmin o `psql`. El script requiere una base con codificación UTF8 y conserva el historial.
5. Después de subir los cambios a GitHub, espera el despliegue automático o inicia **Manual Deploy**. Revisa los logs y abre `https://sistema-experto-electrico.onrender.com/`.

Para cargar el esquema desde PowerShell, copia temporalmente la **External Database URL** de Render en la variable de entorno (no la guardes en `.env` ni en Git) y ejecuta:

```powershell
$env:RENDER_DATABASE_URL = "<External Database URL de Render>"
$env:PGCLIENTENCODING = "UTF8"
psql -v ON_ERROR_STOP=1 "$env:RENDER_DATABASE_URL" -f "sql\esquema_y_datos.sql"
Remove-Item Env:RENDER_DATABASE_URL
```
