import React from 'react'
import { useQuery } from '@tanstack/react-query'
import * as api from '../api'
import { useQueryContext } from '../query-context'
import { useSiteContext } from '../site-context'

type FunnelStep = {
  name: string
  visitors: number
  conversion_from_start: number | null
  conversion_from_previous: number | null
  drop_off: number
  drop_off_percentage: number | null
}

type FunnelReport = { steps: FunnelStep[] }

const number = new Intl.NumberFormat()
const percent = new Intl.NumberFormat(undefined, {
  style: 'percent',
  maximumFractionDigits: 1
})

function percentage(value: number | null) {
  return value == null ? '—' : percent.format(value / 100)
}

export default function Funnel({ funnelName }: { funnelName: string }) {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const funnel = site.funnels.find(({ name }) => name === funnelName)
  const { period, date, from, to } = query
  const path = `/api/stats/${encodeURIComponent(site.domain)}/lbframe-funnels/${funnel?.id}`

  const report = useQuery<FunnelReport>({
    queryKey: ['lbframe-funnel', path, period, date, from, to],
    queryFn: () => api.get(path, { ...query, filters: [], comparison: null }),
    enabled: Boolean(funnel),
    refetchInterval: period === 'realtime' ? 30_000 : false
  })

  if (!funnel) return null

  return (
    <section className="mt-4">
      <h4 className="font-semibold dark:text-gray-100">{funnel.name}</h4>
      <p className="mt-1 text-sm text-gray-500 dark:text-gray-400">
        Plausible’s daily salt rotation resets visitor identity, ending active
        journeys, and funnels ignore dashboard filters and date comparisons.
      </p>
      {report.isPending && (
        <p role="status" className="mt-4 text-sm">
          Loading funnel…
        </p>
      )}
      {report.isError && (
        <p role="alert" className="mt-4 text-sm text-red-600 dark:text-red-400">
          {report.error.message || 'Could not load funnel.'}
        </p>
      )}
      {report.data && <Steps steps={report.data.steps} />}
    </section>
  )
}

function Steps({ steps }: { steps: FunnelStep[] }) {
  return (
    <div className="mt-4 overflow-x-auto">
      <table className="w-full text-sm tabular-nums">
        <thead className="text-gray-500 dark:text-gray-400">
          <tr className="border-b border-gray-200 dark:border-gray-700">
            <th scope="col" className="p-2 text-left">
              Step
            </th>
            <th scope="col" className="p-2 text-right">
              Visitors
            </th>
            <th scope="col" className="p-2 text-right">
              From start
            </th>
            <th scope="col" className="p-2 text-right">
              From previous
            </th>
            <th scope="col" className="p-2 text-right">
              Drop-off
            </th>
          </tr>
        </thead>
        <tbody>
          {steps.map((step, index) => (
            <tr
              key={index}
              className="border-b border-gray-200 dark:border-gray-700"
            >
              <th scope="row" className="min-w-32 p-2 text-left font-medium">
                <div>
                  {index + 1}. {step.name}
                </div>
                <div
                  aria-hidden="true"
                  className="mt-1 h-1.5 rounded bg-gray-200 dark:bg-gray-700"
                >
                  <div
                    className="h-full rounded bg-indigo-500"
                    style={{ width: `${step.conversion_from_start ?? 0}%` }}
                  />
                </div>
              </th>
              <td className="p-2 text-right">{number.format(step.visitors)}</td>
              <td className="p-2 text-right">
                {percentage(step.conversion_from_start)}
              </td>
              <td className="p-2 text-right">
                {index === 0 ? '—' : percentage(step.conversion_from_previous)}
              </td>
              <td className="whitespace-nowrap p-2 text-right">
                {index === 0
                  ? '—'
                  : `${number.format(step.drop_off)} (${percentage(step.drop_off_percentage)})`}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
