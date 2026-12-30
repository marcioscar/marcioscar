import { redirect } from 'react-router'
import type { Route } from './+types/sair'
import { sair } from '~/lib/auth.server'

export const loader = () => redirect('/')
export const action = ({ request }: Route.ActionArgs) => sair(request)
