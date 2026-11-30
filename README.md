# Sistema experto eléctrico

Aplicación web Flask con PostgreSQL para realizar diagnósticos eléctricos.

## Ejecutar localmente

1. Crea el entorno virtual e instala las dependencias:

   ```powershell
   py -3.13 -m venv venv
   .\venv\Scripts\Activate.ps1
   pip install -r requirements.txt
   ```

2. Copia `.env.example` como `.env` y configura tus credenciales:

   ```powershell
   Copy-Item .env.example .env
   ```

3. Crea o carga la base de datos en PostgreSQL:

   ```powershell
   psql -U postgres -d sistema_experto_db -f sql/esquema_y_datos.sql
   ```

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

Desde la carpeta del proyecto:

```powershell
git init
git add .
git commit -m "Primer despliegue del sistema experto eléctrico"
git branch -M main
git remote add origin https://github.com/USUARIO/REPOSITORIO.git
git push -u origin main
```

Después crea el repositorio en GitHub sin inicializarlo con README, licencia o `.gitignore`.

## Desplegar como sitio web

GitHub Pages no puede ejecutar Flask ni PostgreSQL. Para publicar la aplicación completa usa un proveedor que admita Python, como Render o Railway:

1. Crea una base PostgreSQL administrada.
2. Ejecuta `sql/esquema_y_datos.sql` en esa base.
3. Conecta el repositorio de GitHub al proveedor.
4. Configura `DATABASE_URL` o las variables `DB_*` en el panel del servicio.
5. Usa el comando de inicio `gunicorn app:app`.
6. Configura `DB_SSLMODE=require` si el proveedor exige SSL.
