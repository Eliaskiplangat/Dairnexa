import type { ReactNode } from 'react'
import { Navigate, Route, Routes } from 'react-router-dom'
import { useAuth } from './auth/AuthContext'
import { RequirePermission } from './components/RequirePermission'
import { AnimalForm } from './pages/AnimalForm'
import { Breeding } from './pages/Breeding'
import { ExpenseForm } from './pages/ExpenseForm'
import { Expenses } from './pages/Expenses'
import { FarmShell } from './pages/FarmShell'
import { Herd } from './pages/Herd'
import { Home } from './pages/Home'
import { Login } from './pages/Login'
import { Milk } from './pages/Milk'
import { Money } from './pages/Money'
import { Onboarding } from './pages/Onboarding'
import { SaleDetail } from './pages/SaleDetail'
import { SaleForm } from './pages/SaleForm'
import { Sales } from './pages/Sales'
import { Settings } from './pages/Settings'
import { Budgets } from './pages/Budgets'

function RequireSession({ children }: { children: ReactNode }) {
  const { session } = useAuth()
  return session ? <>{children}</> : <Navigate to="/login" replace />
}

export function App() {
  return (
    <Routes>
      <Route path="/login" element={<Login />} />
      <Route
        path="/onboarding"
        element={
          <RequireSession>
            <Onboarding />
          </RequireSession>
        }
      />

      <Route element={<FarmShell />}>
        <Route index element={<Home />} />
        <Route path="milk" element={<RequirePermission permission="view_milk"><Milk /></RequirePermission>} />
        <Route path="herd" element={<RequirePermission permission="view_herd"><Herd /></RequirePermission>} />
        <Route path="herd/new" element={<RequirePermission permission="edit_herd"><AnimalForm /></RequirePermission>} />
        <Route path="herd/:id" element={<RequirePermission permission="view_herd"><AnimalForm /></RequirePermission>} />
        <Route path="money" element={<RequirePermission permission="view_money"><Money /></RequirePermission>} />
        <Route path="money/sales" element={<RequirePermission permission="view_money"><Sales /></RequirePermission>} />
        <Route path="money/sales/new" element={<RequirePermission permission="manage_money"><SaleForm /></RequirePermission>} />
        <Route path="money/sales/:id" element={<RequirePermission permission="view_money"><SaleDetail /></RequirePermission>} />
        <Route path="money/expenses" element={<RequirePermission permission="view_money"><Expenses /></RequirePermission>} />
        <Route path="money/expenses/new" element={<RequirePermission permission="manage_money"><ExpenseForm /></RequirePermission>} />
        <Route path="money/budgets" element={<RequirePermission permission="view_money"><Budgets /></RequirePermission>} />
        <Route path="breeding" element={<RequirePermission permission="view_reproduction"><Breeding /></RequirePermission>} />
        <Route path="settings" element={<Settings />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
