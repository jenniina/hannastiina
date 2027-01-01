import express, { Express } from 'express'
import cors from 'cors'
import routes from './routes'
import path from 'path'
import fs from 'fs'
import sequelize from './config/database'
import './models/palvelu'
import './models/jarjestys'
import './models/associations'
import { mongoSanitize } from './middleware/mongoSanitize'
import { rateLimit } from './middleware/rateLimit'

require('dotenv').config()

const app: Express = express()

app.disable('x-powered-by')

const PORT: string | number = process.env.PORT ?? 4000

let databaseReady = false

app.use(cors())
app.use(express.json({ limit: '1mb' }))
app.use(express.urlencoded({ extended: true, limit: '1mb' })) // Middleware to parse URL-encoded form data
app.use(mongoSanitize())

// Basic API rate limiting (login gets a stricter limiter at the route level).
app.use(
  '/api/',
  rateLimit({
    windowMs: 60_000,
    max: 300,
    message: 'Liikaa pyyntöjä, yritä pian uudelleen.',
  })
)
app.use('/api/', (_req, res, next) => {
  if (!databaseReady) {
    res.status(503).json({ error: 'Database is not ready' })
    return
  }
  next()
})
app.use('/api/', routes)

// Serve Vike client output (prerendered HTML lives under dist/client/<path>/index.html)
const distClientPath = path.join(__dirname, 'dist', 'client')
app.use(express.static(distClientPath))

// Catch-all: prefer prerendered HTML if it exists, else fallback to SPA index.
app.get('*', (req, res) => {
  const urlPath = req.path.replace(/^\/+/, '').replace(/\/+$/, '')
  const prerenderedHtmlPath = path.join(distClientPath, urlPath, 'index.html')

  if (fs.existsSync(prerenderedHtmlPath)) {
    res.sendFile(prerenderedHtmlPath)
    return
  }

  res.sendFile(path.join(distClientPath, 'index.html'))
})

const connectToDatabase = async (): Promise<void> => {
  let retryDelay = 5000

  while (!databaseReady) {
    try {
      console.log('Attempting database connection', {
        host: process.env.DB_HOST,
        port: process.env.DB_PORT ?? 3306,
        database: process.env.DB_NAME,
        usernameConfigured: Boolean(process.env.DB_USER),
        passwordConfigured: Boolean(process.env.DB_PASSWORD),
      })
      try {
        const response = await fetch('https://api4.ipify.org', {
          signal: AbortSignal.timeout(10000),
        })

        console.log('Outgoing public IP:', await response.text())
      } catch (error) {
        console.error('Internet connectivity test failed:', error)
      }
      await sequelize.authenticate()
      console.log('Connection has been established successfully.')
      const forceSync = process.env.DB_SYNC_FORCE === 'true'
      await sequelize.sync({ force: forceSync })
      databaseReady = true
      console.log('Database is ready.')
    } catch (error) {
      console.error('Unable to connect to the database:', error)
      await new Promise<void>((resolve) => setTimeout(resolve, retryDelay))
      retryDelay = Math.min(retryDelay * 2, 60_000)
    }
  }
}

app.listen(PORT, () => {
  console.log(`Server running on port ${PORT}`)
  void connectToDatabase()
})
